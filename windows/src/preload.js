'use strict';

const { contextBridge, ipcRenderer } = require('electron');

window.addEventListener('online', () => ipcRenderer.send('ccf:online'));

contextBridge.exposeInMainWorld('ccfApi', {
  localService: (action,arg) => ipcRenderer.invoke('ccf:localService',action,arg),
  photo: () => ipcRenderer.invoke('ccf:photo'),
  refreshIssues: () => ipcRenderer.invoke('ccf:refreshIssues'),
  getState: () => ipcRenderer.invoke('ccf:getState'),
  refreshData: () => ipcRenderer.invoke('ccf:refreshData'),
  savePreferences: (partial) => ipcRenderer.invoke('ccf:savePreferences', partial),
  toggleStar: (itemId) => ipcRenderer.invoke('ccf:toggleStar', itemId),
  hideItem: (itemId) => ipcRenderer.invoke('ccf:hideItem', itemId),
  restoreHidden: () => ipcRenderer.invoke('ccf:restoreHidden'),
  toggleConference: (baseName, excludeMode) => ipcRenderer.invoke('ccf:toggleConference', baseName, excludeMode),
  addConferences: (baseNames, excludeMode) => ipcRenderer.invoke('ccf:addConferences', baseNames, excludeMode),
  clearConferenceList: (excludeMode) => ipcRenderer.invoke('ccf:clearConferenceList', excludeMode),
  openExternal: (url) => ipcRenderer.invoke('ccf:openExternal', url),
  exportICS: (item) => ipcRenderer.invoke('ccf:exportICS', item),
  exportCalendar: (ids,prefix) => ipcRenderer.invoke('ccf:exportCalendar',ids,prefix),
  exportBatchICS: (scope) => ipcRenderer.invoke('ccf:exportBatchICS', scope),
  exportPreferences: () => ipcRenderer.invoke('ccf:exportPreferences'),
  importPreferences: () => ipcRenderer.invoke('ccf:importPreferences'),
  copySummary: (item) => ipcRenderer.invoke('ccf:copySummary', item),
  openSettings: (pane) => ipcRenderer.invoke('ccf:openSettings', pane),
  togglePopoverFromBar: () => ipcRenderer.invoke('ccf:togglePopoverFromBar'),
  showBarContextMenu: () => ipcRenderer.invoke('ccf:showBarContextMenu'),
  resetTaskbarBarPosition: () => ipcRenderer.invoke('ccf:resetTaskbarBarPosition'),
  resetWidgetPosition: () => ipcRenderer.invoke('ccf:resetWidgetPosition'),
  resizeTaskbar: (width) => ipcRenderer.invoke('ccf:resizeTaskbar', width),
  hidePopover: () => ipcRenderer.invoke('ccf:hidePopover'),
  sendTestNotification: () => ipcRenderer.invoke('ccf:sendTestNotification'),
  checkSoftwareUpdate: () => ipcRenderer.invoke('ccf:checkSoftwareUpdate'),
  quitApp: () => ipcRenderer.invoke('ccf:quitApp'),
  onStateUpdated: (cb) => {
    const handler = (_, state) => cb(state);
    ipcRenderer.on('ccf:stateUpdated', handler);
    return () => ipcRenderer.removeListener('ccf:stateUpdated', handler);
  },
  onSwitchPane: (cb) => {
    const handler = (_, pane) => cb(pane);
    ipcRenderer.on('ccf:switchPane', handler);
    return () => ipcRenderer.removeListener('ccf:switchPane', handler);
  },
});
