@echo off
title Voice Remote Typing - Stop
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0fixbom.ps1"
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0stop.ps1"
