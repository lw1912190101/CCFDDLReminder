'use strict';

const fs = require('node:fs');
const path = require('node:path');
const {randomUUID} = require('node:crypto');

function setupLocalServices({store,ipcMain,dialog,clipboard,nativeImage,settingsWindow,notify}) {
  const sync = store.continuity;
  let occupied = false;
  const confirm = async (message,detail,buttons) => (await dialog.showMessageBox(settingsWindow(), {
    type:'question',message,detail,buttons,cancelId:0,defaultId:0,
  })).response;

  async function reconcile(folder) {
    const result = sync.reconcile(folder);
    if (!result.conflict) return result;
    const answer = await confirm('文件夹和本机内容不同',
      '文件夹版本更新于 ' + new Date(sync.conflict.updated_at).toLocaleString()
      + '。请选择保留哪一份。替换前会在本机保存另一份备份，取消将保留两份原始内容。',
      ['取消','保留本机，更新文件夹','使用文件夹，更新本机']);
    if (answer !== 1 && answer !== 2) {
      if (folder !== sync.config.folder) { sync.conflict = null; sync.status = ''; }
      return {canceled:true};
    }
    return sync.reconcile(folder,answer === 1 ? 'local' : 'remote');
  }

  const commands = {
    async chooseFolder() {
      const {canceled,filePaths} = await dialog.showOpenDialog(settingsWindow(),{
        title:'选择偏好同步文件夹',properties:['openDirectory','createDirectory'],
      });
      return canceled ? {canceled:true} : reconcile(filePaths[0]);
    },
    syncNow:() => reconcile(sync.config.folder),
    disconnect() { sync.disconnect(); return {ok:true}; },
    backupNow() {
      sync.backup(store.preferences,true);
      return {ok:true,message:'已创建手动备份。'};
    },
    async restore(name) {
      const answer = await confirm('恢复这份本机备份？','当前偏好会先自动备份，已连接的文件夹会同步此次恢复。',['取消','恢复']);
      if (answer !== 1) return {canceled:true};
      sync.restore(name);
      return {ok:true,message:'已恢复备份'};
    },
    async enableCalendar() {
      await store.calendar.start();
      return {ok:true};
    },
    disableCalendar() { store.calendar.stop(); return {ok:true}; },
    copyCalendar() {
      if (!store.calendar.url) throw new Error('请先开启日历订阅');
      clipboard.writeText(store.calendar.url);
      return {ok:true,message:'已复制本机私密地址'};
    },
    async choosePhoto() {
      const {canceled,filePaths} = await dialog.showOpenDialog(settingsWindow(), {
        title:'选择本机背景图片',properties:['openFile'],
        filters:[{name:'图片',extensions:['jpg','jpeg','png']}],
      });
      if (canceled) return {canceled:true};
      const source = filePaths[0];
      const stat = await fs.promises.stat(source);
      if (!stat.isFile() || stat.size > 20*1024*1024 || !/\.(png|jpe?g)$/i.test(source)) {
        throw new Error('请选择不超过 20 MB 的 JPG 或 PNG 图片');
      }
      let image = nativeImage.createFromPath(source);
      if (image.isEmpty()) throw new Error('无法读取图片');
      const {width,height} = image.getSize();
      if (Math.max(width,height)>1600) image = image.resize(width > height ? {width:1600} : {height:1600});
      const tmp = path.join(store.baseDir, randomUUID()+'.jpg');
      try {
        await fs.promises.writeFile(tmp,image.toJPEG(88),{flag:'wx'});
        await fs.promises.rename(tmp,store.photoFile);
      } finally { await fs.promises.rm(tmp,{force:true}).catch(()=>{}); }
      store.photoVersion = Date.now();
      store.savePreferences({art_mode:'photo'});
      return {ok:true};
    },
    async clearPhoto() {
      if (store.preferences.art_mode === 'photo') store.savePreferences({art_mode:'scenery'});
      await fs.promises.rm(store.photoFile,{force:true});
      store.photoVersion = 0;
      return {ok:true};
    },
  };
  ipcMain.handle('ccf:photo', async () => {
    if (!store.photoVersion || store.preferences.art_mode !== 'photo') return '';
    try {
      const file = await fs.promises.readFile(store.photoFile);
      return 'data:image/jpeg;base64,' + file.toString('base64');
    } catch { return ''; }
  });
  ipcMain.handle('ccf:localService',async (event,action,arg) => {
    if (!settingsWindow() || settingsWindow().webContents !== event.sender || !Object.hasOwn(commands,action)) {
      return {ok:false,error:'请从设置窗口执行此操作'};
    }
    if (occupied) return {ok:false,error:'请先完成当前操作'};
    occupied = true;
    try {
      return await commands[action](arg);
    } catch (error) {
      return {ok:false,error:error.message};
    } finally {
      occupied = false;
      notify();
    }
  });

  store.calendar.start(true).then(() => { if (store.calendar.url) notify(); }).catch(() => notify());
  return function checkFolder() {
    if (occupied || !sync.config.folder || sync.config.paused || sync.conflict) return;
    const before = store.preferences;
    try { sync.reconcile(); }
    catch (error) { sync.status = '同步未完成，保留两端内容。' + error.message; }
    if (before !== store.preferences) notify();
  };
}

module.exports = {setupLocalServices};
