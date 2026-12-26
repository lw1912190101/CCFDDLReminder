'use strict';

// Only fixed publisher endpoints are requested. A journal added by the user is never crawled.
const https = require('node:https');
const { dateKey, isDay, daysApart } = require('./renderer/format');

const com = 'https://www.comsoc.org';
const jos = 'https://www.jos.org.cn';
const iot = 'https://ieee-iotj.org';
const sources = [
  ['iotj','NW-iotj','IEEE IoT-J',iot + '/special-issues/'],
  ['jsac', 'NW-jsac', 'IEEE JSAC', com + '/publications/journals/ieee-jsac/cfp'],
  ['jos', 'CN-11-2560-TP', '软件学报', jos + '/jos/news/list?category_id=zkzw'],
  ['tnsm', 'NW-tnsm', 'IEEE TNSM', com + '/publications/journals/ieee-tnsm/cfp'],
].map(([id,journal_id,name,url]) => ({id,journal_id,name,url,automatic:true}));
const query = 'title=&page=1&field=content&category_id=zkzw&page_size=20';
const months = 'january february march april may june july august september october november december'.split(' ');
const cnDate = /截稿(?:时间|日期)?(?:延长至|延至)?[：:]?\s*(\d{4})年\s*(\d{1,2})月\s*(\d{1,2})日/g;
const enDate = /\b(\d{1,2}) ([a-z]+) (20\d\d)\b/gi;
const bodyDate = /Manuscript Submission(?: Deadline)?\s*:\s*(\d{1,2}) ([a-z]+) (20\d\d)\b/gi;
const requireValue = (value,message) => {
  if (!value) throw new Error(message);
  return value;
};

async function request(url, form = '') {
  const target = new URL(url);
  requireValue([com, jos, iot].includes(target.origin) && !target.username && !target.password, '非官方来源');
  const response = await new Promise((resolve,reject) => {
    const req = https.request(target, {
      method:form ? 'POST' : 'GET',
      signal:AbortSignal.timeout(22000),
      headers:{
        'User-Agent':'CCFDDLReminder/3.0',
        'Accept-Encoding':'identity',
        ...(form ? {'Content-Type':'application/x-www-form-urlencoded','Content-Length':Buffer.byteLength(form)} : {}),
      },
    },resolve);
    req.on('error',reject);
    req.end(form);
  });
  if (response.statusCode !== 200) {
    response.destroy();
    throw new Error('HTTP ' + response.statusCode);
  }
  const chunks = [];
  let length = 0;
  for await (const chunk of response) {
    length += chunk.length;
    requireValue(length <= 4_000_000, '响应过大');
    chunks.push(chunk);
  }
  return Buffer.concat(chunks).toString('utf8').replace(/^\uFEFF/, '');
}

function plain(s) {
  return String(s).replace(/<(s|strike|del|script|style)\b[^>]*>[\s\S]*?<\/\1\s*>/gi, '')
    .replace(/<span\b[^>]*\bstyle=["'][^"']*line-through[^"']*["'][^>]*>[\s\S]*?<\/span>/gi,'')
    .replace(/<[^>]*>/g,' ').replace(/&nbsp;/gi,' ').replace(/&amp;/g,'&')
    .replace(/&quot;/g,'"').replace(/&apos;/g,"'")
    .replace(/&#(x[0-9a-f]+|\d+);/gi, (_,n) => String.fromCodePoint(parseInt(n.replace(/^x/i,''),/^x/i.test(n) ? 16 : 10)))
    .replace(/\s+/g,' ').trim();
}

function uniqueDay(text, pattern) {
  const dates = new Set();
  for (const [,a,b,c] of text.matchAll(pattern)) {
    const [year,month,day] = pattern === cnDate ? [a,b,c] : [c,months.indexOf(b.toLowerCase())+1,a];
    const date = [year,month,day].map(n => String(n).padStart(2,'0')).join('-');
    dates.add(requireValue(isDay(date) && date,'无效截稿日期'));
  }
  return requireValue(dates.size === 1 && [...dates][0], '截稿日期缺失或冲突');
}

async function josRows(fetch, today) {
  const {rows} = JSON.parse(await fetch(jos + '/jos/ajax/news_search', query));
  requireValue(Array.isArray(rows) && rows.some(row => row.title?.includes('专刊征文')), '征稿列表结构变化');
  const results = [];
  for (const row of rows.slice(0,20)) {
    const title = plain(row.title);
    if (!title.includes('专刊征文')) continue;
    const id = requireValue(/^\d+$/.test(row.id) && String(row.id), '征稿编号有变');
    if (!title.match(cnDate) && Number(row.send_time?.slice(0,4)) < Number(today.slice(0,4))-1) continue;
    const name = title.split('专刊征文')[1].split(/[（(](?:论文)?截稿/)[0].replace(/^[：: ]+/, '').trim();
    results.push({id,title:requireValue(name,'缺少专刊题目'),url:jos+'/jos/news/view/'+id, label:title, pattern:cnDate});
  }
  return results;
}

async function comRows(fetch, source) {
  const doc = await fetch(source.url);
  const table = doc.match(/<h2[^>]*>\s*Special Issue\s*<\/h2>[\s\S]*?<table\b[^>]*>([\s\S]*?)<\/table>/i)?.[1];
  requireValue(table && plain(table).includes('Manuscript Submission Deadline'), '特刊表头有变');
  const results = [];
  for (const [,row] of table.matchAll(/<tr\b[^>]*>([\s\S]*?)<\/tr>/gi)) {
    const cells = Array.from(row.matchAll(/<td\b[^>]*>([\s\S]*?)<\/td>/gi), m => m[1]);
    if (!cells.length) continue;
    requireValue(cells.length === 3 && row.includes('manuscript-submission-date'), '征稿列有变');
    const path = cells[0].match(/href="(\/publications\/journals\/ieee-[a-z]+\/cfp\/[a-z0-9_-]+)"/i)?.[1];
    const url = com + path;
    requireValue(url.startsWith(source.url + '/'), '征稿链接有变');
    const label = plain(cells[2]);
    results.push({id:path.split('/').pop(), title:requireValue(plain(cells[0]),'缺少专刊题目'), url,
      closed:label.toLowerCase() === 'closed', label, pattern:enDate});
  }
  return requireValue(results.length && results, '未查到征稿状态');
}

async function iotRows(fetch,source) {
  const html = (await fetch(source.url)).replace(/<!--[\s\S]*?-->/g,'');
  const [,list] = html.split(/<h4\b[^>]*>\s*Upcoming Special Issues\s*<\/h4>/i);
  const [active,closed] = requireValue(list,'未找到近期征稿').split(/<h4\b[^>]*>\s*Closed Special Issues\s*<\/h4>/i);
  requireValue(closed !== undefined, '未找到征稿分区');
  const results = [];
  for (const section of [active,closed]) {
    for (const [,row] of section.matchAll(/<li\b[^>]*>([\s\S]*?)<\/li>/gi)) {
      if (!/Submission Deadline/i.test(row)) continue;
      const link = row.match(/<a href="(https:\/\/ieee-iotj\.org\/wp-content\/uploads\/\d{4}\/\d{2}\/([a-z0-9_-]+)\.pdf)"[^>]*>([\s\S]*?)<\/a>/i);
      if (section === closed && !link) continue;
      requireValue(link,'征稿链接有变');
      const label = plain(row).replace(/Submission Deadline:\s*(?:Extended to )?([a-z]+)\s+(\d{1,2})(?:st|nd|rd|th)?,\s*(20\d\d)/gi,
        'Manuscript Submission: $2 $1 $3');
      results.push({id:link[2],url:link[1],title:plain(link[3]),pattern:bodyDate,label,closed:section === closed});
    }
  }
  return requireValue(results.some(row => !row.closed) && results,'未查到开放征稿列表');
}

// When the list disagrees with the detail page retain the previous date for review.
// A closed item remains in the audit cache and cannot reappear after a later network error.
async function syncSource(source, previous, fetch, today) {
  const chinese = source.id === 'jos';
  const listingOnly = source.id === 'iotj';
  const rows = chinese ? await josRows(fetch,today) : listingOnly ? await iotRows(fetch,source) : await comRows(fetch,source);
  const old = new Map(previous.map(e => [e.id,e]));
  const items = new Map();
  let uncertain = 0;
  let requests = 0;
  for (const row of rows) {
    const id = 'issue:' + source.id + ':' + row.id;
    const prior = old.get(id);
    try {
      const deadline = row.closed ? null : uniqueDay(row.label, row.pattern);
      if (row.closed || deadline < today) {
        if (prior) items.set(id, {...prior,status:'closed'});
        continue;
      }
      if (!listingOnly) {
        requireValue(++requests <= 24,'待核实条目过多');
        let body;
        try { body = await fetch(row.url); } catch { throw new Error('征稿详情下载失败'); }
        if (chinese) body = body.split(/<body\b[^>]*>/i).pop().replace(/<div class="news_title">[\s\S]*?<\/div>/g,'');
        requireValue(uniqueDay(plain(body),chinese ? cnDate : bodyDate) === deadline, '公告与列表日期不一致');
      }
      requireValue(!items.has(id) || items.get(id).deadline === deadline, '重复的截稿信息不一致');
      items.set(id, {
        id,journal_id:source.journal_id,title:row.title,deadline,url:row.url,source:source.id,
        discovered_at:prior?.discovered_at || today,
        previous:prior && prior.deadline !== deadline ? prior.deadline : prior?.previous || '',
        status:'open',
      });
    } catch (error) {
      if (error.message === '征稿详情下载失败') throw error;
      uncertain++;
      if (prior) items.set(id, {...prior,status:'check'});
      else items.delete(id);
    }
  }
  for (const entry of previous) {
    if (items.has(entry.id) || entry.deadline < today) continue;
    items.set(entry.id, {...entry,status:entry.status === 'closed' ? 'closed' : 'check'});
  }
  return {issues:[...items.values()], uncertain};
}

function normalize(feed) {
  const data = Array.isArray(feed?.issues) ? feed.issues : [];
  const issues = data.filter(e => e && isDay(e.deadline) && typeof e.id === 'string' && typeof e.title === 'string'
    && /^https:\/\/[^\s]+$/.test(e.url) && ['open','check','closed'].includes(e.status));
  const supplied = Array.isArray(feed?.sources) ? feed.sources.filter(Boolean) : [];
  return {issues,sources:[...sources.map(s => ({
    checked_at:'',ok:false,message:'尚未检查',...supplied.find(item => item.id === s.id),...s,
  })),...supplied.filter(s => !sources.some(item => item.id === s.id) && !s.automatic)]};
}

// Cache records are scoped to the exact publisher endpoint. A damaged or partial file
// cannot erase the bundled list, change the network targets or inject another publisher.
function withCache(seed, cache) {
  const base = normalize(seed);
  if (!Array.isArray(cache?.issues) || !Array.isArray(cache?.sources)) return base;
  const sourceList = [];
  const result = [];
  const valid = normalize(cache).issues;
  for (const source of base.sources) {
    const original = base.issues.filter(item => item.source === source.id);
    const prior = source.automatic && cache.sources.find(s => s?.id === source.id && s.url === source.url
      && s.journal_id === source.journal_id && typeof s.ok === 'boolean' && Number.isFinite(Date.parse(s.checked_at)));
    const items = valid.filter(item => item.source === source.id && item.journal_id === source.journal_id
      && item.id.startsWith('issue:' + source.id + ':') && isDay(item.discovered_at)
      && (source.id === 'jos' ? /^https:\/\/www\.jos\.org\.cn\/jos\/news\/view\/\d+$/.test(item.url)
        : source.id === 'iotj' ? /^https:\/\/ieee-iotj\.org\/wp-content\/uploads\/\d{4}\/\d{2}\/[\w-]+\.pdf$/i.test(item.url)
          : item.url.startsWith(source.url + '/') && /^[\w-]+$/.test(item.url.slice(source.url.length+1))));
    const usable = prior && (items.length || !original.length)
      && new Set(items.map(item => item.id)).size === items.length;
    sourceList.push(usable ? {...source,ok:prior.ok,checked_at:prior.checked_at,message:String(prior.message || '')} : source);
    result.push(...(usable ? items : original));
  }
  return {sources:sourceList,issues:result};
}

async function refresh(feed, fetch = request, now = new Date()) {
  const today = dateKey(now);
  const reports = await Promise.all(feed.sources.map(async source => {
    const items = feed.issues.filter(issue => issue.source === source.id);
    if (!source.automatic) return {source,issues:items};
    try {
      const {issues,uncertain} = await syncSource(source,items,fetch,today);
      const checked_at = uncertain ? source.checked_at : now.toISOString();
      const count = issues.filter(e => e.status === 'open').length;
      return {issues,source:{...source,checked_at,ok:!uncertain,
        message:uncertain ? uncertain + ' 项未能核实，保留旧记录' : (source.id === 'iotj' ? '官网列表' : '已核对官网') + ' · ' + count + ' 项开放征稿'}};
    } catch (error) {
      return {issues:items,source:{...source,ok:false,message:'检查失败，保留缓存 · ' + error.message.slice(0,60)}};
    }
  }));
  return {
    sources:reports.map(r => r.source),
    issues:[...reports.flatMap(r => r.issues),...feed.issues.filter(e => !feed.sources.some(s => s.id === e.source))],
  };
}

function visible(feed, nowMs = Date.now()) {
  const today = dateKey(new Date(nowMs));
  const index = new Map(feed.sources.map(s => [s.id,s]));
  return feed.issues.filter(e => e.status !== 'closed' && e.deadline >= today).map(e => ({
    ...e, name:index.get(e.source)?.name || e.journal_id,
    stale:e.status === 'check' || !index.get(e.source)?.ok,
    days:daysApart(today,e.deadline),
  })).sort((a,b) => a.deadline.localeCompare(b.deadline));
}

module.exports = { normalize, withCache, refresh, visible, request, uniqueDay };
