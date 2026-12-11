@echo off

REM run_pm.bat - launch the Property Management client (Oracle Forms 6i runtime, Windows).

REM Requires TNS_ADMIN to point at the folder containing tnsnames.ora (see config\tnsnames.ora.template).

setlocal

set FORMS60_PATH=%~dp0..\build;%FORMS60_PATH%

REM No userid: PM_LOGIN connects the session itself with LOGON(), so the schema owner is never used by the client.
f60run module=PM_LOGIN

endlocal

