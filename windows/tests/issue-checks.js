'use strict';
const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {DataStore} = require('../src/store');
const {normalize, withCache, refresh} = require('../src/issues');

const now = new Date(2091,0,12,12);
const seed = normalize(require('../assets/issues.json'));
const sample = seed.issues.find(x=>x.source==='jsac');
const jsac = seed.sources.find(x=>x.id==='jsac');

test('DataStore 重启时旧缓存不得覆盖新版本快照，同秒的毫秒时间戳仍可比较', t=>{
  const dir = fs.mkdtempSync(path.join(os.tmpdir(),'ccfddl-feed-'));
  t.after(()=>fs.rmSync(dir,{recursive:true,force:true}));
  const cache = structuredClone(seed);
  const s = cache.sources.find(x=>x.id==='jsac');
  const title = '旧记录';
  cache.issues.find(x=>x.id===sample.id).title = title;
  const read = ()=>{
    fs.writeFileSync(path.join(dir,'issues.json'), JSON.stringify(cache));
    return new DataStore(dir).issueFeed.issues.find(x=>x.id===sample.id).title;
  };
  s.checked_at = '2001-01-02T00:00:00Z';
  assert.equal(read(), sample.title);
  s.checked_at = new Date(Date.parse(jsac.checked_at)+123).toISOString();
  assert.equal(read(), title);
});

test('部分缓存保留同源其他有效条目，拒绝错配链接、错误日期与错误标识', ()=>{
  const cache = structuredClone(seed);
  const group = seed.issues.filter(x=>x.source==='iotj');
  const [first,second] = group;
  cache.issues = cache.issues.filter(x=>x.id!==second.id);
  assert(withCache(seed,cache).issues.some(x=>x.id===second.id));
  for(const patch of [{url:second.url},{deadline:'2091-02-29'},{previous:'bad'},{id:first.id+'-wrong'}]){
    const broken = structuredClone(seed);
    Object.assign(broken.issues.find(x=>x.id===first.id),patch);
    assert.deepEqual(withCache(seed,broken).issues.find(x=>x.id===first.id),first);
  }
});

const comRow = date => '<tr><td><a href="/publications/journals/ieee-jsac/cfp/test">Test Topic</a></td>' +
  '<td>1 January 2092</td><td class="manuscript-submission-date">'+date+'</td></tr>';
const comList = dates => '<h2>Special Issue</h2><table><th>Manuscript Submission Deadline</th>'+
  dates.map(comRow).join('')+'</table>';
const future='7 May 2091', past='4 January 2091';
const comRun = (feed,dates,body=future)=>refresh(feed,async url=>url.endsWith('/test')
  ? 'Manuscript Submission: '+body : comList(dates), now);
const baseline = ()=>comRun({issues:[],sources:[jsac]},[future]);

test('列表改为过去日期时须核对正文，确认后保留原日期并关闭',async ()=>{
  const before = await baseline();
  const uncertain=await comRun(before,[past]);
  assert.equal(uncertain.issues[0].status,'check');
  assert.equal(uncertain.issues[0].deadline,'2091-05-07');
  const corrected=await comRun(before,[past],past);
  assert.equal(corrected.issues[0].status,'closed');
  assert.equal(corrected.issues[0].previous,'2091-05-07');
  assert.equal(corrected.issues[0].deadline,'2091-01-04');
});

test('重复记录先分组再核对，冲突不因排序改变，正常重复只取一次正文',async ()=>{
  const before = await baseline();
  for (const labels of [[past,future],[future,past],[future,'Closed'],['8 May 2091',future]]) {
    const next = await comRun(before,labels);
    assert.deepEqual(next.issues,[{...before.issues[0],status:'check'}]);
    assert.equal(next.sources[0].ok,false);
  }
  let calls=0;
  const next=await refresh(before,url=>url.endsWith('/test')
    ? (calls++, 'Manuscript Submission Deadline: '+future) : comList([future,future]),now);
  assert.equal(calls,1);
  assert.deepEqual(next.issues,before.issues);
});

test('标题不能替代征稿正文，支持中文延期、删除线、日期中的空格',async ()=>{
  const initial = {issues:[],sources:seed.sources.filter(x=>x.id==='jos')};
  const run = (text,feed=initial,title='截稿日期：2091年5月7日')=>refresh(feed,url=>url.endsWith('/news_search')
    ? JSON.stringify({rows:[{id:'12',title:'专刊征文：样例（'+title+'）'}]}) : text,now);
  const first = await run('<body>论文截稿时间：2091年5月7日</body>');
  const heading = await run("<body><div class='news_title'>截稿日期：2091年5月7日</div></body>",first);
  assert.equal(heading.issues[0].status,'check');
  const updated = await run('<body>截稿时间延期至：<span style="text-decoration:line-through">2091年4月7日</span>2091 年 5 月 10 日</body>',first,'截稿时间延期至：2091年5月10日');
  assert.equal(updated.issues[0].deadline,'2091-05-10');
  assert.equal(updated.issues[0].previous,'2091-05-07');
});

test('失联不清空日程，消失标待核对，过期时保留关闭历史',async ()=>{
  const before = await baseline();
  const offline=await refresh(before,()=>{throw new Error('offline');},now);
  assert.deepEqual(offline.issues,before.issues);
  assert.equal(offline.sources[0].checked_at,before.sources[0].checked_at);
  const missing=url=>comList(['Closed']).replace('/test','/different');
  const check=await refresh(before,missing,now);
  assert.equal(check.issues[0].status,'check');
  const expired=await refresh(before,missing,new Date(2091,5,1,12));
  assert.deepEqual(expired.issues,[{...before.issues[0],status:'closed'}]);
});
