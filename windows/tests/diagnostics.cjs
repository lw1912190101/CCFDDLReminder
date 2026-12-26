'use strict';

// 仅自检便携包使用这个入口。正式安装包和便携版不包含测试脚本。
const { build } = require('../package.json');
module.exports = {
  ...build,
  appId: 'com.ccfddl.reminder.diagnostics',
  productName: 'CCFDDLDiagnostics',
  extraMetadata: { main: 'tests/native-taskbar.js' },
  directories: { output: 'dist/diagnostics' },
  files: [...build.files, 'tests/native-taskbar.js'],
  portable: { artifactName: 'CCFDDLReminder-${version}-Windows-x64-Diagnostics.${ext}' },
};
