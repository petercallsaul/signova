@echo off
rem Signova: double-click this file. One window leads through everything.
title Signova
cd /d "%~dp0model\knn" 2>nul
if not exist start.py (
  echo Please extract the whole zip file first: right-click it, "Extract all".
  pause
  exit /b 1
)
set PY=py
py -c "import sys; sys.exit(sys.version_info < (3, 9))" >nul 2>nul || set PY=python
%PY% -c "import sys; sys.exit(sys.version_info < (3, 9))" >nul 2>nul || set PY="%LOCALAPPDATA%\Programs\Python\Python312\python.exe"
%PY% -c "import sys; sys.exit(sys.version_info < (3, 9))" >nul 2>nul
if errorlevel 1 (
  echo Python is missing. Installing it for this user...
  winget install -e --id Python.Python.3.12 --scope user --accept-source-agreements --accept-package-agreements
)
%PY% -c "import serial, numpy, sklearn, matplotlib" >nul 2>nul
if errorlevel 1 (
  echo Installing the Python packages, once...
  %PY% -m pip install --user pyserial numpy scikit-learn matplotlib
)
%PY% start.py %*
pause
