@echo off
chcp 65001 >nul
setlocal
cd /d "%~dp0"

echo [1/3] 运行 Windows 核心单元测试...
node tests\test.js
if errorlevel 1 exit /b 1

echo [2/3] 安装依赖（Electron 与 electron-builder）...
call npm install
if errorlevel 1 exit /b 1

echo [3/3] 打包 Windows 安装程序 (.exe) 与绿色便携版...
call npm run dist:win
if errorlevel 1 exit /b 1

echo.
echo 打包完成！输出文件位于 windows\dist\ 目录。
endlocal
