@echo off
chcp 65001 >nul
title 启动语音按钮服务
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0语音按钮服务.ps1"
