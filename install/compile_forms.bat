@echo off
REM compile_forms.bat - Oracle Forms 6i command-line generation (Windows, client-server).
REM Requires Forms 6i Developer (f60gen.exe on PATH). NOT run here: Forms 6i is not available in
REM the sandbox that produced this project.
REM
REM Before running:
REM   1. Build each .fmb / .mmb / .pll in Forms Builder 6i from the text specs in forms\ (the .txt
REM      files describe blocks, items and canvases; the trigger text is in forms\triggers\).
REM   2. Set the connect string for this command window only, for example
REM        set PM_USERID=PM_OWNER@PMDEV
REM      f60gen prompts for the password when it is not part of PM_USERID. Do not store a
REM      password in this file.
REM Usage: install\compile_forms.bat   (run from the project root)
setlocal
set FORMS_DIR=forms
set BUILD_DIR=build
if "%PM_USERID%"=="" (
  echo Set PM_USERID first, for example: set PM_USERID=PM_OWNER@PMDEV
  exit /b 1
)
if not exist %BUILD_DIR% mkdir %BUILD_DIR%

REM 1. PL/SQL library first (.pll -> .plx); the forms attach PM_LIB.
f60gen module=%FORMS_DIR%\lib\PM_LIB.pll module_type=library userid=%PM_USERID% batch=yes compile_all=yes
if errorlevel 1 goto failed
copy /y %FORMS_DIR%\lib\PM_LIB.pll %BUILD_DIR%\ >nul

REM 2. Menu (.mmb -> .mmx)
f60gen module=%FORMS_DIR%\menus\PM_MENU.mmb module_type=menu userid=%PM_USERID% output_file=%BUILD_DIR%\PM_MENU.mmx batch=yes
if errorlevel 1 goto failed

REM 3. Form modules (.fmb -> .fmx)
for %%F in (LOGIN MAIN CUSTOMER CUST_SEARCH POLICY CLAIM REFERRAL MORATORIUM BILLING INSPECTION REPORTS AUDIT) do (
  f60gen module=%FORMS_DIR%\PM_%%F.fmb module_type=form userid=%PM_USERID% output_file=%BUILD_DIR%\PM_%%F.fmx batch=yes compile_all=yes
  if errorlevel 1 goto failed
)
echo Done. Runtime modules are in %BUILD_DIR%. Each module also writes a .err file next to its source.
endlocal
exit /b 0

:failed
echo Generation failed. Read the .err file of the module named above and send it back for fixing.
endlocal
exit /b 1
