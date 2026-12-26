'use strict';

function renderAppearance(body) {
  body.innerHTML = `
    <section class="appearance-preview" id="artPreview" aria-label="外观预览"></section>
    <section class="appearance-controls">
      <div class="form-row">
        <span class="card-title">界面主题</span>
        <div class="seg" role="group" aria-label="界面主题">
          <button data-theme-choice="system">跟随系统</button>
          <button data-theme-choice="light">暖纸浅色</button>
          <button data-theme-choice="dark">松墨深色</button>
        </div>
      </div>
      <div class="form-row">
        <span class="card-title">山景模式</span>
        <div class="seg art-options" role="group" aria-label="山景模式">
          <button data-art-mode="scenery">山景</button>
          <button data-art-mode="daylight">随时段</button>
          <button data-art-mode="season">四季</button>
          <button data-art-mode="ink">水墨</button>
          <button data-art-mode="solid">纯色</button>
          <button data-art-mode="glass">玻璃</button>
          <button data-art-mode="minimal">极简</button>
          <button data-art-mode="photo">自选图片</button>
        </div>
      </div>
      <div class="form-row" id="photoRow" hidden>
        <span class="hint">仅在本机保存背景副本，支持 JPG、PNG，最大 20 MB。</span>
        <div class="button-group">
          <button class="btn" data-photo-action="choosePhoto">更换图片…</button>
          <button class="btn" data-photo-action="clearPhoto">移除副本</button>
        </div>
      </div>
      <div class="form-row" id="phaseRow" hidden>
        <span class="hint">按本地时间切换光影，可在上方预览各时段</span>
        <div class="button-group" role="group" aria-label="预览时段">
          <button class="pill" data-phase="">当前</button>
          ${Object.entries(phases).map(([phase,label]) => `<button class="pill" data-phase="${phase}">${label}</button>`).join('')}
        </div>
      </div>
      <div class="form-row" id="dateStyleRow">
        <label class="card-title" for="artListStyle">列表日期</label>
        <select id="artListStyle" class="form-input">
          <option value="scenery">山景日期卡</option><option value="plain">极简文字日期</option>
        </select>
      </div>
    </section>
    <section id="sceneChooser">
      <div class="form-row">
        <span class="card-title">固定场景</span>
        <button id="autoScene" class="pill" data-scene-choice="auto">随会议切换</button>
      </div>
      <div id="sceneGrid" role="group" aria-label="选择固定山景"></div>
    </section>
    <p class="hint" id="artStatus" role="status"></p>`;

  const save = async changes => {
    try {
      await window.ccfApi.savePreferences(changes);
    } catch {
      if (activePane !== 'appearance') return;
      updateAppearance();
      byId('artStatus').textContent = '无法保存，请检查文件权限后重试。';
    }
  };
  byId('artListStyle').onchange = event => save({list_style:event.target.value});
  body.querySelector('.appearance-controls').onclick = async event => {
    const data = event.target.closest('button')?.dataset;
    if (!data) return;
    if ('phase' in data) {
      byId('artPreview').dataset.phase = data.phase;
      updateAppearance();
    }
    if (data.photoAction || (data.artMode === 'photo' && !state.photoVersion)) {
      const result = await runService(data.photoAction || 'choosePhoto');
      if (byId('artStatus') && result.error) byId('artStatus').textContent = result.error;
      return;
    }
    if (data.themeChoice) save({theme:data.themeChoice});
    if (data.artMode) {
      delete byId('artPreview').dataset.phase;
      save({art_mode:data.artMode});
    }
  };
  byId('sceneChooser').onclick = event => {
    const button = event.target.closest('[data-scene-choice]');
    if (button) save({art_scene:button.dataset.sceneChoice});
  };
  updateAppearance();
}

function updateAppearance() {
  const {art, scene, light} = document.documentElement.dataset;
  const minimal = art === 'minimal';
  const fixed = ['season','solid','minimal','photo'].includes(art);
  const preview = byId('artPreview');
  const phase = light === 'original' ? light : (preview.dataset.phase || light);
  const item = state.filtered[0];
  const name = item?.conference || 'ICML';
  const sceneName = scene === 'auto' ? conferenceScenery(name).scene : scene;
  const sceneLabel = ({solid:'纯色',photo:'自选图片'})[art] || sceneTitles[scenes.indexOf(sceneName)];
  const key = JSON.stringify([art,scene,phase,name,item?.deadline_ts,item && displayName(item)]);
  preview.dataset.light = phase;
  if (preview.dataset.key !== key) {
    preview.dataset.key = key;
    preview.innerHTML = `
      ${landscapeMarkup(name)}
      <div class="preview-title">
        <span>${item ? esc(item.journal_name || '下一项截止') : '外观预览'}</span>
        <strong class="${item?.day ? 'preview-issue' : ''}">${item ? esc(item.day ? item.full_name : displayName(item)) : 'CCF DDL'}</strong>
      </div>
      <span class="preview-count mono"></span>
      <span class="scene-caption">${minimal ? '极简' : sceneLabel + (phases[phase] ? ' · ' + phases[phase] : '')}</span>`;
  }
  preview.querySelector('.preview-count').textContent = item
    ? itemTypeLabel(item, state.deadlineTypeLabels) + ' · ' + eventRemaining(item,state.nowMs)
    : '暂无符合条件的截止';
  byId('photoRow').hidden = !state.photoVersion;
  byId('phaseRow').hidden = art !== 'daylight';
  byId('dateStyleRow').hidden = minimal;
  byId('artListStyle').value = state.preferences.list_style || 'scenery';
  byId('sceneChooser').hidden = fixed;
  const grid = byId('sceneGrid');
  if (fixed) grid.replaceChildren();
  else if (!grid.children.length) {
    grid.innerHTML = scenes.map((name,i) => `
      <button class="scene-tile" data-scene-choice="${name}" title="固定为${sceneTitles[i]}">
        <img src="../../assets/Landscapes/${name}.jpg" alt=""/><span>${sceneTitles[i]}</span>
      </button>`).join('');
  }
  const selections = {
    themeChoice:state.preferences.theme || 'system', artMode:art, sceneChoice:scene, phase:preview.dataset.phase || '',
  };
  byId('pageBody').querySelectorAll('button:not([data-photo-action])').forEach(btn => {
    const selected = Object.entries(btn.dataset).some(([key,value]) => selections[key] === value);
    btn.classList.toggle('active', selected);
    btn.setAttribute('aria-pressed', selected);
  });
  byId('artStatus').textContent = minimal
    ? '极简模式隐藏山景和图片日期卡。切换回山景模式后，恢复此前的场景和日期样式。'
    : art === 'season' ? '3–5 月春樱，6–8 月夏野，9–11 月秋山，12–2 月霜冬。'
    : art === 'solid' ? '使用松墨色背景，保留日期卡的文字层次。'
    : art === 'photo' ? '你的图片仅在本机使用，不进入导出配置或文件夹同步。'
    : art === 'daylight'
      ? '晨曦 05–09 时　·　日光 09–17 时　·　暮色 17–20 时　·　夜幕 20–05 时'
      : scene === 'auto' ? '按会议匹配山景。选择任一场景，即可在所有倒计时中固定使用。'
        : '已固定为' + sceneLabel + '。选择「随会议切换」可恢复自动匹配。';
}
