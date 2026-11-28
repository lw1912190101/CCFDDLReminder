'use strict';

const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('ccfApi', {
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
  copySummary: (item) => ipcRenderer.invoke('ccf:copySummary', item),
  openSettings: (pane) => ipcRenderer.invoke('ccf:openSettings', pane),
  togglePopoverFromBar: () => ipcRenderer.invoke('ccf:togglePopoverFromBar'),
  showBarContextMenu: () => ipcRenderer.invoke('ccf:showBarContextMenu'),
  resetTaskbarBarPosition: () => ipcRenderer.invoke('ccf:resetTaskbarBarPosition'),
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
