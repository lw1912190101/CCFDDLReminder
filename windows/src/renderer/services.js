'use strict';

async function runService(command,arg) {
  try {
    return await window.ccfApi.localService(command,arg);
  } catch {
    return {error:'操作未完成，请检查文件权限。'};
  }
}

function renderServices(body) {
  body.insertAdjacentHTML('afterbegin',`
    <div id="services">
      <section class="card">
        <div class="form-row"><strong class="card-title">文件夹同步</strong><span class="badge badge-none" id="folderFlag"></span></div>
        <p class="hint">选择本地或已挂载的同步文件夹，在设备间共享设置、关注、收藏与个人截止。每分钟核对一次，有冲突时暂停并保留两份内容。</p>
        <p class="hint">文件夹内的 JSON 包含个人备注，请选择可信目录。背景图片、窗口位置与开机启动仅保存在本机。</p>
        <div id="folderStatus" class="hint"></div>
        <div class="button-group">
          <button class="btn btn-primary" id="chooseFolder" data-service="chooseFolder">选择文件夹…</button>
          <button class="btn" id="syncNow" data-service="syncNow">立即同步</button>
          <button class="btn btn-ghost" id="disconnect" data-service="disconnect">停止同步</button>
        </div>
      </section>
      <section class="card">
        <div class="form-row"><strong class="card-title">本机备份</strong>
          <button class="btn" data-service="backupNow">立即备份</button></div>
        <p class="hint">更改共享设置前自动备份，保留最近 20 份。手动备份单独保留。</p>
        <div class="sync-controls">
          <select class="form-input" id="backupList" aria-label="选择历史备份"></select>
          <button class="btn" id="restoreBackup" data-service="restore">恢复备份…</button>
        </div>
      </section>
      <section id="calendarService" class="card">
        <div class="form-row"><strong class="card-title">本机日历订阅</strong><span class="badge badge-none" id="calendarFlag"></span></div>
        <p class="hint">开启后复制私密地址，粘贴到支持本地 HTTP 订阅的桌面日历。仅限本机，应用运行期间可读取筛选后的日程和备注。关闭后原地址失效。</p>
        <div class="button-group">
          <button id="enableCalendar" class="btn btn-primary" data-service="enableCalendar">开启订阅</button>
          <button id="copyCalendar" class="btn btn-primary" data-service="copyCalendar">复制私密地址</button>
          <button id="disableCalendar" class="btn" data-service="disableCalendar">关闭订阅</button>
        </div>
      </section>
      <div role="status" id="serviceStatus" class="notice"></div>
    </div>`);
  byId('services').onclick = async event => {
    const button = event.target.closest('[data-service]');
    if (!button) return;
    const status = byId('serviceStatus');
    const result = await runService(button.dataset.service,byId('backupList').value);
    if (!status.isConnected) return;
    status.classList.toggle('error',!result.ok);
    status.textContent = result.canceled ? '' : result.error || result.message || '';
    if (status.textContent) status.scrollIntoView({block:'nearest'});
  };
  updateServices();
}

function updateServices() {
  const {transfer,calendarEnabled} = state;
  byId('folderFlag').textContent = transfer.conflict ? '冲突待处理' : transfer.folder ? '已连接' : '未开启';
  byId('chooseFolder').textContent = transfer.folder ? '更改文件夹…' : '选择文件夹…';
  byId('folderStatus').textContent = [transfer.folder,transfer.message,transfer.last ? '最近同步 ' + fmtShortDate(transfer.last) : ''].filter(Boolean).join('　·　');
  byId('folderStatus').hidden = !byId('folderStatus').textContent;
  byId('syncNow').hidden = byId('disconnect').hidden = !transfer.folder;
  byId('syncNow').textContent = transfer.conflict ? '处理冲突…' : '立即同步';
  const backup = byId('backupList');
  const key = JSON.stringify(transfer.backups);
  if (backup.dataset.key !== key) {
    const selected = backup.value;
    backup.dataset.key = key;
    backup.innerHTML = transfer.backups.map((file,index) =>
      `<option value="${esc(file)}">${index+1}　${file.includes('-manual-') ? '手动' : '自动'}　${new Date(Number(file.slice(0,13))).toLocaleString('zh-CN',{hour12:false})}</option>`).join('') ||
      '<option>暂无备份</option>';
    if (selected && transfer.backups.includes(selected)) backup.value = selected;
  }
  byId('restoreBackup').disabled = backup.disabled = !transfer.backups.length;
  byId('calendarFlag').textContent = state.calendarError || (calendarEnabled ? '正在本机提供订阅' : '未开启');
  byId('enableCalendar').hidden = calendarEnabled;
  byId('disableCalendar').hidden = !calendarEnabled && !state.calendarError;
  byId('copyCalendar').hidden = !calendarEnabled;
}
