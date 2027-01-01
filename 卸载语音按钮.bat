@echo off
chcp 65001 >nul
title 语音输入 · 卸载
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0卸载.ps1"
