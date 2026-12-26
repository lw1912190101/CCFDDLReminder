'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { randomUUID, randomBytes, createHash } = require('node:crypto');
const http = require('node:http');
const { isDeepStrictEqual } = require('node:util');
const parser = require('./parser');

const maxBytes = 5 * 1024 * 1024;
const filename = 'CCFDDLReminder-sync.json';
const requiredFields = Object.keys(parser.portablePreferences(parser.DEFAULT_PREFERENCES))
  .filter(key => key !== 'skipped_release_version' && key !== 'issue_sync');
const backupName = /^\d{13}-(?:manual-)?[\da-f-]+\.json$/;

function checkedJSON(file) {
  const stat = fs.lstatSync(file);
  if (!stat.isFile() || stat.size > maxBytes) throw new Error('仅支持小于 5 MB 的普通配置文件');
  return JSON.parse(fs.readFileSync(file,'utf8').replace(/^\uFEFF/, ''));
}

function portable(prefs) {
  const values = parser.portablePreferences(prefs);
  delete values.issue_sync;
  return values;
}

function digest(values) {
  return createHash('sha256').update(JSON.stringify(values)).digest('hex');
}

class Continuity {
  constructor(store) {
    this.store = store;
    this.dir = path.join(store.baseDir, 'backups');
    this.file = path.join(store.baseDir, 'folder-sync.json');
    this.config = store._readJson(this.file, {}) || {};
    this.status = '';
    this.conflict = null;
    if (store.preferencesDamaged || this.config.paused) this.status = '本机配置异常，自动同步已暂停。请恢复备份或导入配置后再同步。';
  }

  pauseForRecovery() {
    if (!this.config.folder || this.config.paused) return;
    const config = {folder:this.config.folder,paused:true};
    this.store._atomicWriteJson(this.file,config);
    this.config = config;
  }

  backups() {
    if (!fs.existsSync(this.dir)) return [];
    return fs.readdirSync(this.dir).filter(name => backupName.test(name)).sort().reverse();
  }

  backup(prefs, manual = false) {
    // Storage is local. Never copy the sync path, window position or subscription secret.
    const latest = this.backups()[0];
    const now = Math.max(Date.now(), latest ? Number(latest.slice(0,13)) + 1 : 0);
    const name = now + (manual ? '-manual-' : '-') + randomUUID() + '.json';
    this.store._atomicWriteJson(path.join(this.dir,name),portable(prefs));
    for (const old of this.backups().filter(file => !file.includes('-manual-')).slice(20)) {
      try { fs.unlinkSync(path.join(this.dir,old)); } catch { /* retry at the next save */ }
    }
  }

  restore(name) {
    if (typeof name !== 'string' || !backupName.test(name)) throw new Error('无效备份');
    this.apply(portable(checkedJSON(path.join(this.dir,name))));
  }

  apply(values) {
    const incoming = {...values};
    if (this.store.preferences.art_mode === 'photo') delete incoming.art_mode;
    this.store.savePreferences(incoming);
  }

  snapshot() {
    let backups = [];
    try { backups = this.backups(); } catch { /* Unavailable storage must not block the window. */ }
    return {
      backups, folder:this.config.folder || '', last:this.config.last || '', message:this.status,
      conflict:this.conflict ? this.conflict.updated_at : null,
    };
  }

  disconnect() {
    this.store._atomicWriteJson(this.file,{});
    this.config = {};
    this.conflict = null;
    this.status = '已停止文件夹同步，原文件保留。';
  }

  // A conflict never silently selects a side. Re-read revision + digest before committing
  // a choice, including the first association with an existing file.
  reconcile(folder = this.config.folder, choice) {
    if (!folder || !path.isAbsolute(folder)) throw new Error('请选择同步文件夹');
    if (this.store.preferencesDamaged || !this.store.validDiskPreferences()) {
      this.pauseForRecovery();
      throw new Error('本机配置无法读取，已暂停同步。请恢复备份或重新导入。');
    }
    const target = path.join(folder,filename);
    const config = folder === this.config.folder ? this.config : {};
    if (config.revision && !fs.existsSync(this.store.prefFile) && config.hasLocal) {
      this.pauseForRecovery();
      throw new Error('本机配置暂时缺失，已暂停同步。');
    }
    const local = portable(this.store.preferences);
    const localDigest = digest(local);
    let raw;
    try { raw = checkedJSON(target); }
    catch (error) {
      if (error.code !== 'ENOENT') throw error;
      if (config.revision) throw new Error('同步文件暂时缺失，已暂停写入。请确认文件夹可用。');
    }
    if (raw !== undefined && (raw?.schema !== 1 || typeof raw.revision !== 'string' || !/^[a-f\d]{8}-(?:[a-f\d]{4}-){3}[a-f\d]{12}$/i.test(raw.revision) ||
        typeof raw.updated_at !== 'string' || !Number.isFinite(Date.parse(raw.updated_at)))) {
      throw new Error('无法识别同步文件，已保留两端数据。');
    }
    if (raw && !requiredFields.every(key => raw.preferences?.[key] != null)) {
      throw new Error('同步文件缺少必要的偏好字段，已保留两端数据。');
    }
    const incoming = raw && portable(raw.preferences);
    const remoteDigest = raw && digest(incoming);
    const same = raw && isDeepStrictEqual(local,incoming);
    const changedHere = config.digest !== localDigest;
    const changedThere = raw && (config.revision !== raw.revision || config.remoteDigest !== remoteDigest);
    const conflict = raw && !same && changedHere && changedThere;
    const check = {folder,revision:raw?.revision,updated_at:raw?.updated_at,remoteDigest,localDigest};
    if (choice && (!conflict || !isDeepStrictEqual(this.conflict,check))) {
      this.conflict = null;
      throw new Error('数据在确认期间发生变化，请重新同步。');
    }
    if (conflict && !['local','remote'].includes(choice)) {
      this.conflict = check;
      this.status = '本机与文件夹内容不同，已暂停同步。';
      return {conflict:true};
    }
    let revision = raw?.revision;
    let message = '两端内容一致';
    let remoteAfter = remoteDigest;
    if (!same && (choice === 'remote' || (changedThere && !changedHere))) {
      this.apply(incoming);
      message = '已从文件夹更新本机';
    } else if (!same && (changedHere || !raw)) {
      if (raw) this.backup(incoming);
      revision = randomUUID();
      const next = {schema:1, revision, updated_at:new Date().toISOString(), preferences:local};
      if (Buffer.byteLength(JSON.stringify(next,null,2)) > maxBytes) throw new Error('同步内容超过 5 MB，未写入。');
      if (!fs.statSync(folder).isDirectory()) throw new Error('同步目录不可用');
      // A file can change between the initial read and the backup.
      if (raw ? !isDeepStrictEqual(raw,checkedJSON(target)) : fs.existsSync(target)) {
        throw new Error('同步文件正在变化，已暂停写入。');
      }
      this.store._atomicWriteJson(target,next);
      remoteAfter = localDigest;
      message = '已将本机设置写入文件夹';
    }
    const next = {folder,revision,hasLocal:fs.existsSync(this.store.prefFile),digest:digest(portable(this.store.preferences)),remoteDigest:remoteAfter};
    if (!isDeepStrictEqual(next, {folder:config.folder,hasLocal:config.hasLocal,revision:config.revision,digest:config.digest,remoteDigest:config.remoteDigest})) {
      next.last = new Date().toISOString();
      this.store._atomicWriteJson(this.file,next);
      this.config = next;
    }
    this.status = message;
    this.conflict = null;
    return {ok:true,message};
  }
}

// A read-only calendar feed for local clients. No listeners on LAN interfaces or public URLs.
class CalendarServer {
  constructor(store) {
    this.store = store;
    this.file = path.join(store.baseDir,'local-calendar.json');
    this.url = '';
    this.error = '';
  }

  async start(resume = false) {
    if (this.server) return;
    const prior = this.store._readJson(this.file,null);
    if (resume && !prior) return;
    // A failed automatic resume must not trap every explicit re-enable on the occupied port.
    const rebind = !resume && this.portInUse;
    const token = !rebind && /^[a-f\d]{48}$/.test(prior?.token) ? prior.token : randomBytes(24).toString('hex');
    const port = !rebind && Number.isInteger(prior?.port) && prior.port > 1024 && prior.port <= 65535 ? prior.port : 0;
    const route = '/' + token + '.ics';
    const server = http.createServer((req,res) => {
      res.setHeader('Cache-Control','no-store');
      if (req.headers.host !== '127.0.0.1:' + server.address()?.port || req.url !== route ||
         !['GET','HEAD'].includes(req.method) || req.headers.origin) {
        res.writeHead(404); res.end(); return;
      }
      const events = this.store.getFilteredItems();
      const ics = parser.buildICS(events) || 'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//CCFDDL//Windows//ZH\r\nEND:VCALENDAR\r\n';
      res.writeHead(200,{'Content-Type':'text/calendar; charset=utf-8'});
      res.end(req.method === 'HEAD' ? '' : ics);
    });
    this.server = server;
    try {
      await new Promise((resolve,reject) => {
        server.once('error',reject);
        server.listen(port,'127.0.0.1',resolve);
      });
      server.unref();
      const bound = server.address().port;
      this.store._atomicWriteJson(this.file,{port:bound,token});
      this.url = 'http://127.0.0.1:' + bound + route;
      this.error = '';
      this.portInUse = false;
    } catch (error) {
      server.close();
      this.server = null;
      this.portInUse = error.code === 'EADDRINUSE';
      this.error = this.portInUse ? '原订阅端口被占用，请重新开启并在日历中订阅新地址。'
        : '本机订阅启动失败，请检查端口或文件权限。';
      throw new Error(this.error);
    }
  }

  stop() {
    this.server?.close();
    this.server?.closeAllConnections();
    this.server = null;
    this.url = this.error = '';
    if (fs.existsSync(this.file)) fs.unlinkSync(this.file);
  }
}

module.exports = { Continuity, CalendarServer };
