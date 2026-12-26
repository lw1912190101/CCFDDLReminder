'use strict';

// Test the production scheduler, parsers and local data services without touching user storage.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {DataStore} = require('../src/store');
const issues = require('../src/issues');
const parser = require('../src/parser');
const {dateKey,daysApart,eventDay,eventRemaining} = require('../src/renderer/format');
const local = (d,h = 10) => new Date(2030,0,d,h);

function workspace(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(),'ccfddl-v3-'));
  t.after(() => fs.rmSync(dir,{recursive:true,force:true}));
  return dir;
}

function comRow(label = '4 January 2030') {
  return '<h2>Special Issue</h2><table><tr><th>Manuscript Submission Deadline</th></tr>' +
    '<tr><td><a href="/publications/journals/ieee-jsac/cfp/topic">A &amp; B</a></td><td>Editors</td>' +
    '<td class="manuscript-submission-date">' + label + '</td></tr></table>';
}

function requestFixture(url,body) {
  if (url.endsWith('ieee-jsac/cfp')) return comRow();
  if (url.endsWith('/cfp/topic')) return 'Abstract Submission: 20 December 2029. Manuscript Submission Deadline: <s>2 January 2030</s> 4 January 2030';
  if (url.endsWith('/jos/ajax/news_search')) {
    assert.match(body,/category_id=zkzw/);
    return JSON.stringify({rows:[{title:'专刊征文：测试（截稿延长至2030年1月5日）',id:42}]});
  }
  if (url.endsWith('/view/42')) return '<body><div class="news_title">截稿时间：2030年1月4日</div>截稿日期：2030年1月5日</body>';
  if (url.endsWith('/special-issues/')) return '<h4>Upcoming Special Issues</h4><ul>' +
    '<li><a href="https://ieee-iotj.org/wp-content/uploads/2029/12/Topic.pdf">Topic</a>' +
    '<br/>Submission Deadline: Extended to January 9th, 2030</li></ul><h4>Closed Special Issues</h4>';
  throw new Error('source unavailable');
}

test('逐源核实特刊，区分摘要、延期、官网列表、关闭和不可访问', async t => {
  const dir = workspace(t);
  const store = new DataStore(dir);
  store.issueFeed = issues.normalize({});
  const now = local(1);
  await store.refreshIssues(requestFixture,now);
  const feed = store.issueFeed;
  assert.equal(feed.issues.length,3);
  const item = feed.issues.find(i => i.source === 'jsac');
  assert.equal(item.deadline,'2030-01-04');
  assert.equal(item.title,'A & B');
  assert.equal(feed.issues.find(i => i.source === 'jos').title,'测试');
  assert.equal(feed.issues.find(i => i.source === 'iotj').deadline,'2030-01-09');
  assert.equal(feed.sources.find(s => s.id === 'tnsm').ok,false);
  assert.equal(new DataStore(dir).issueFeed.issues.filter(i => ['jsac','jos','iotj'].includes(i.source)).length,3);
  const moved = await issues.refresh(feed,(url,form) => url.includes('/ieee-jsac/cfp')
    ? url.endsWith('/topic') ? 'Manuscript Submission: 10 January 2030' : comRow('10 January 2030')
    : requestFixture(url,form),local(2));
  const changed = moved.issues.find(i => i.id === item.id);
  assert.equal(changed.previous,item.deadline);
  assert.equal(changed.deadline,'2030-01-10');
  assert.equal(changed.discovered_at,'2030-01-01');
  const mismatch = await issues.refresh(moved,(url,form) => url.endsWith('/topic')
    ? 'Manuscript Submission: 5 January 2030' : requestFixture(url,form),local(2));
  assert.deepEqual(mismatch.issues.find(i => i.id === item.id),{...changed,status:'check'});
  const closed = await issues.refresh(moved,url => url.endsWith('/cfp') ? comRow('Closed') : '',local(2));
  assert.equal(closed.issues.find(i => i.id === item.id).status,'closed');
  assert(!issues.visible(closed,+now).some(i => i.id === item.id));
  const offline = await issues.refresh(moved,() => {throw new Error('offline');},local(2));
  assert.deepEqual(offline.issues,moved.issues);
  assert.deepEqual(offline.sources.map(s => s.checked_at),moved.sources.map(s => s.checked_at));
  await assert.rejects(issues.request('https://example.org'));
  await assert.rejects(issues.request('http://www.comsoc.org'));
  await assert.rejects(issues.request('https://www.comsoc.org.example.org'));
});

test('日期型特刊按关注或收藏加入，全天日历和分级提醒不用虚构时刻', async t => {
  const store = new DataStore(workspace(t));
  store.issueFeed = await issues.refresh(issues.normalize({}),requestFixture,local(1));
  store.items = [];
  const now = +local(1);
  const issue = store.issueFeed.issues.find(it => it.source === 'jsac');
  assert.equal(store.getFilteredItems(now).length,0);
  store.savePreferences({followed_journals:[issue.journal_id]});
  const [event] = store.getFilteredItems(now);
  assert.equal(eventDay(event),'2030-01-04');
  assert.equal(eventRemaining(event,now),'3 天');
  assert(!event.deadline_ts);
  const ics = parser.buildICS([event]);
  assert.match(ics,/DTSTART;VALUE=DATE:20300104/);
  assert.doesNotMatch(ics,/DTSTART:|DTEND:|VALARM|undefined/);
  assert.equal(eventRemaining(event,+local(4,23)), '今日截稿');
  assert.equal(store.getFilteredItems(+local(5)).length,0);
  store.savePreferences({followed_journals:[],starred_ids:[event.id],notify_starred:true});
  const fired = [];
  const emit = (it,hours,days) => { assert.equal(hours,null); fired.push(days); };
  for (const t of [local(1,8),local(1,9),local(1,10),local(2),local(3),local(4),local(4,23)]) {
    store.notifyStarred(emit,+t);
  }
  assert.deepEqual(fired,[3,1,0]);
  store.savePreferences({ignored_issues:[event.id]});
  assert.deepEqual(store.getStarredItems(now),[]);
  assert.deepEqual(store.getFilteredItems(now),[]);
  assert.equal(daysApart('2030-03-10','2030-03-11'),1);
  assert.equal(dateKey(local(1)), '2030-01-01');
});

test('自动快照、文件夹双向同步、冲突暂停、修订验证和独立设备设置',t => {
  const dir = workspace(t);
  const a = new DataStore(path.join(dir,'a'));
  const b = new DataStore(path.join(dir,'b'));
  const localSync = a.continuity;
  const other = b.continuity;
  const profile = {'AI-pami':{indexing:'测试',year:'2025',website:'https://example.org'}};
  a.savePreferences({theme:'dark',issue_sync:false,widget_layout:'issues',journal_profiles:profile});
  assert.throws(() => a.savePreferences({journal_profiles:{'AI-pami':{submission:'file:///tmp'}}}));
  assert.throws(() => a.savePreferences({journal_profiles:{'AI-pami':{source:'https://user:pwd@example.org'}}}));
  assert.throws(() => a.savePreferences({widget_scale:129}));
  assert.throws(() => a.savePreferences({widget_opacity:29}));
  assert.equal(parser.portablePreferences({art_mode:'photo'}).art_mode,'scenery');
  assert(localSync.reconcile(dir).ok);
  assert(other.reconcile(dir).conflict);
  assert.equal(b.preferences.theme,'system');
  assert(!other.config.folder);
  assert(other.reconcile(dir,'remote').ok);
  assert.equal(b.preferences.theme,'dark');
  assert.equal(b.preferences.issue_sync,true);
  assert.deepEqual(b.preferences.journal_profiles,profile);
  b.savePreferences({theme:'light'});
  other.reconcile();
  localSync.reconcile();
  assert.equal(a.preferences.theme,'light');
  a.savePreferences({categories:['AI']});
  b.savePreferences({categories:['DS']});
  localSync.reconcile();
  assert(other.reconcile().conflict);
  assert.deepEqual(b.preferences.categories,['DS']);
  a.savePreferences({categories:['NW']});
  localSync.reconcile();
  assert.throws(() => other.reconcile(dir,'local'),/确认期间/);
  assert(other.reconcile().conflict);
  other.reconcile(dir,'remote');
  assert.deepEqual(b.preferences.categories,['NW']);
  const backup = other.backups()[0];
  other.restore(backup);
  assert.deepEqual(b.preferences.categories,['DS']);
  assert.throws(() => other.restore('../preferences.json'));
  fs.writeFileSync(path.join(dir,'CCFDDLReminder-sync.json'),'{');
  assert.throws(() => other.reconcile());
  assert.deepEqual(b.preferences.categories,['DS']);
  other.backup(b.preferences,true);
  for (let i=0;i<22;i++) b.savePreferences({keywords:[String(i)]});
  assert.equal(other.backups().filter(file => file.includes('-manual-')).length,1);
  assert.equal(other.backups().length,21);
  other.disconnect();
  assert(!other.config.folder);
});

test('本机只读订阅拒绝错误路径和写入，关闭后密钥失效',async t => {
  const store = new DataStore(workspace(t));
  const service = store.calendar;
  t.after(() => service.stop());
  assert(!service.url);
  await service.start();
  const url = service.url;
  assert.match(url,/^http:\/\/127\.0\.0\.1:\d+\/[a-f0-9]{48}\.ics$/);
  assert.equal((await fetch(url+'x')).status,404);
  assert.equal((await fetch(url,{method:'POST'})).status,404);
  assert.equal((await fetch(url,{headers:{Origin:'https://example.com'}})).status,404);
  store.savePreferences({custom_deadlines:[{id:'custom:test',title:'时间表',note:'',deadline_ts:Date.now()/1000+7200}]});
  const response = await fetch(url);
  assert.equal(response.status,200);
  assert.match(await response.text(), /时间表/);
  service.stop();
  await service.start();
  assert.notEqual(service.url.split('/').pop(),url.split('/').pop());
});

test('空缓存或错误来源不能替换内置特刊', () => {
  const seed = issues.normalize(require('../assets/issues.json'));
  const active = seed.issues.filter(i => i.source === 'jsac');
  assert(active.length);
  assert.deepEqual(issues.withCache(seed,{sources:[],issues:[]}).issues.filter(i => i.source === 'jsac'),active);
  const changed = structuredClone(seed);
  const entry = changed.issues.find(i => i.source === 'jsac');
  entry.title = '更新测试';
  assert(issues.withCache(seed,changed).issues.some(i => i.title === '更新测试'));
  changed.sources.find(s => s.id === 'jsac').url = 'https://example.com';
  assert(!issues.withCache(seed,changed).issues.some(i => i.title === '更新测试'));
  assert(issues.withCache(seed,{sources:seed.sources,issues:[]}).issues.length >= seed.issues.length);
});

test('损坏的本机偏好暂停双向同步，修复前共享文件保持原样', t => {
  const dir = workspace(t);
  const root = path.join(dir,'device');
  const initial = new DataStore(root);
  initial.savePreferences({theme:'dark',categories:['DB']});
  initial.continuity.reconcile(dir);
  const target = path.join(dir,'CCFDDLReminder-sync.json');
  const original = fs.readFileSync(target,'utf8');
  fs.writeFileSync(initial.prefFile,'{"broken":');
  const next = new DataStore(root);
  assert(next.preferencesDamaged);
  assert.throws(() => next.continuity.reconcile(),/暂停同步/);
  assert(next.continuity.config.paused);
  assert.equal(fs.readFileSync(target,'utf8'),original);
  next.savePreferences({theme:'light'});
  const restored = new DataStore(root);
  assert(restored.continuity.config.paused);
  assert(restored.continuity.reconcile().conflict);
  assert.equal(fs.readFileSync(target,'utf8'),original);
  assert(restored.continuity.reconcile(dir,'remote').ok);
  assert.equal(restored.preferences.theme,'dark');
  assert(fs.readdirSync(root).some(file => file.startsWith('preferences-invalid-')));
});

test('不完整的共享文件不能清空关注和日程', t => {
  const dir = workspace(t);
  const db = new DataStore(path.join(dir, 'app'));
  db.savePreferences({theme:'dark',included_conferences:['CVPR'],followed_journals:['AI-pami']});
  assert(db.continuity.reconcile(dir).ok);
  const target = path.join(dir,'CCFDDLReminder-sync.json');
  const before = fs.readFileSync(db.prefFile,'utf8');
  const snapshot = JSON.parse(fs.readFileSync(target));
  for (const key of ['followed_journals','included_conferences','starred_ids','custom_deadlines','deadline_overrides']) {
    const broken = structuredClone(snapshot);
    delete broken.preferences[key];
    broken.preferences.theme = 'light';
    const contents = JSON.stringify(broken);
    fs.writeFileSync(target,contents);
    assert.throws(() => db.continuity.reconcile(),/缺少必要/);
    assert.equal(fs.readFileSync(db.prefFile,'utf8'),before);
    assert.equal(fs.readFileSync(target,'utf8'),contents);
  }
});

test('上次订阅端口已占用，手动重启可申请新端口',async t => {
  const db = new DataStore(workspace(t));
  const other = require('node:net').createServer();
  t.after(() => {other.close(); db.calendar.stop()});
  await new Promise((resolve,reject) => other.once('error',reject).listen(0,'127.0.0.1',resolve));
  const port = other.address().port;
  const token = '8'.repeat(48);
  fs.writeFileSync(db.calendar.file,JSON.stringify({port,token}));
  await assert.rejects(db.calendar.start(true),/端口被占用/);
  await db.calendar.start(false);
  assert.notEqual(+new URL(db.calendar.url).port,port);
  assert(!db.calendar.url.includes(token));
  assert.equal((await fetch(db.calendar.url)).status,200);
});

test('隐藏收藏从小组件消失，恢复后星标仍保留。日期型截止按自然日分组',t=>{
  const db = new DataStore(workspace(t));
  const first={id:'custom:hide',title:'已隐藏',note:'',deadline_ts:Date.now()/1000+7200};
  const other={...first,id:'custom:show',title:'可见',deadline_ts:first.deadline_ts+3600};
  db.savePreferences({custom_deadlines:[first,other],starred_ids:[first.id],widget_starred_only:true,hidden_ids:[first.id]});
  assert.equal(db.getStarredItems().length,0);
  assert.deepEqual(db.getSnapshot('3.0.2').widgetItems.map(i=>i.id),[other.id]);
  db.savePreferences({hidden_ids:[]});
  assert.deepEqual(db.getStarredItems().map(i=>i.id),[first.id]);
  const {eventUrgency}=require('../src/renderer/format');
  for (const [days,expected] of [[7,'soon'],[8,'upcoming'],[30,'upcoming'],[31,'later']]) {
    assert.equal(eventUrgency({day:dateKey(local(1+days))},+local(1)),expected);
  }
});
