@echo off
rem ============================================================================
rem  Nasab API (Laravel) for local development.
rem
rem    run_backend.bat           prepare whatever is missing, then serve the API
rem    run_backend.bat setup     prepare only (MySQL, packages, .env, database); do not serve
rem    run_backend.bat reseed    ERASE the local database and load the shared family data again
rem    run_backend.bat queue     also start the queue worker (needed for exports) in its own window
rem    run_backend.bat lan       listen on the network (0.0.0.0) so a real phone can reach it
rem
rem  Settings (set them before running to change them):
rem    NASAB_PORT        port of the API (default 8300). Port 8000 is often used by another
rem                      Laravel app; nasab_app\run_emulator.bat reads the same variable.
rem    XAMPP_DIR         XAMPP folder, used to start MySQL (default C:\xampp)
rem    NASAB_NO_PAUSE=1  do not wait for a key when something fails
rem    DB_DATABASE ...   any DB_ setting of .env can be overridden the same way
rem
rem  The database is never wiped by a normal start: only "reseed" does that, after asking.
rem ============================================================================
setlocal EnableExtensions
cd /d "%~dp0"

if not defined NASAB_PORT set "NASAB_PORT=8300"
if not defined XAMPP_DIR set "XAMPP_DIR=C:\xampp"
set "SERVE_HOST=127.0.0.1"
set "SETUP_ONLY="
set "RESEED="
set "QUEUE="
set "BAD_ARG="

:args
if "%~1"=="" goto args_done
call :read_arg "%~1"
shift
goto args
:args_done
if defined BAD_ARG goto usage

rem ---- 0. tools and safety -----------------------------------------------------
where php >nul 2>&1
if errorlevel 1 if exist "%XAMPP_DIR%\php\php.exe" set "PATH=%XAMPP_DIR%\php;%PATH%"
where php >nul 2>&1
if errorlevel 1 (
    echo PHP was not found. Install XAMPP ^(PHP 8.2 or newer^) or put php on the PATH.
    goto fail
)
if exist ".env" findstr /b /i /c:"APP_ENV=production" ".env" >nul && (
    echo .env says APP_ENV=production. This script is for local development only.
    goto fail
)

rem ---- 1. .env, packages, application key --------------------------------------
if not exist ".env" (
    echo [setup] Creating .env from .env.example
    copy /y ".env.example" ".env" >nul || goto fail
)
if not exist "vendor\autoload.php" (
    where composer >nul 2>&1 || goto no_composer
    echo [setup] Installing the PHP packages with Composer ^(first run only, can take several minutes^)
    call composer install --no-interaction || goto fail
)
findstr /b /c:"APP_KEY=base64:" ".env" >nul || (
    echo [setup] Generating the application key
    php artisan key:generate --force || goto fail
)

rem ---- 2. database settings: the process environment wins over .env -------------
for /f "usebackq tokens=1,* delims==" %%a in (`findstr /b /r "DB_HOST=. DB_PORT=. DB_DATABASE=. DB_USERNAME=. DB_PASSWORD=." ".env"`) do (
    if not defined %%a set "%%a=%%~b"
)
if not defined DB_HOST set "DB_HOST=127.0.0.1"
if not defined DB_PORT set "DB_PORT=3306"
if not defined DB_DATABASE set "DB_DATABASE=nasab"
if not defined DB_USERNAME set "DB_USERNAME=root"
set "LOCAL_DB="
if /i "%DB_HOST%"=="127.0.0.1" set "LOCAL_DB=1"
if /i "%DB_HOST%"=="localhost" set "LOCAL_DB=1"

rem ---- 3. MySQL (XAMPP) and the database ---------------------------------------
if not defined LOCAL_DB (
    echo DB_HOST is %DB_HOST%. This script only looks after a database on this computer.
    echo Run php artisan yourself for any other database.
    goto fail
)
call :listening %DB_PORT% || call :start_mysql || goto fail
set "MYSQL=mysql"
if exist "%XAMPP_DIR%\mysql\bin\mysql.exe" set "MYSQL=%XAMPP_DIR%\mysql\bin\mysql.exe"
set "PW="
if defined DB_PASSWORD set "PW=--password=%DB_PASSWORD%"
rem nasab_testing is the database the backend tests (pest) use.
"%MYSQL%" -h %DB_HOST% -P %DB_PORT% -u %DB_USERNAME% %PW% --default-character-set=utf8mb4 -e "CREATE DATABASE IF NOT EXISTS `%DB_DATABASE%` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci; CREATE DATABASE IF NOT EXISTS nasab_testing CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci" || goto no_db

rem ---- 4. tables and data -------------------------------------------------------
rem No "migrations" table yet = a new database: build it and load the family data.
set "FIRST_RUN="
php artisan migrate:status >nul 2>&1
if errorlevel 1 set "FIRST_RUN=1"
if defined RESEED goto reseed
if defined FIRST_RUN goto first_run
echo [setup] Applying new migrations, if there are any
php artisan migrate --force || goto fail
goto db_done

:first_run
echo [setup] New database: creating the tables and loading the family data ^(a minute or two^)
php artisan migrate --seed --force || goto fail
goto db_done

:reseed
echo.
echo  This ERASES every table of the database "%DB_DATABASE%" ^(people, users, change requests^)
echo  and loads the shared family data again.
set "ANSWER="
set /p "ANSWER=Type YES to continue: "
if /i not "%ANSWER%"=="YES" goto cancelled
php artisan migrate:fresh --seed --force || goto fail
:db_done

if defined SETUP_ONLY goto done

rem ---- 5. the port ---------------------------------------------------------------
call :listening %NASAB_PORT% || goto port_free
call :health || goto port_busy
echo The Nasab API is already running on port %NASAB_PORT%.
goto done
:port_busy
echo.
echo Port %NASAB_PORT% is used by another program that does not answer like the Nasab API:
netstat -ano | findstr /R /C:":%NASAB_PORT% .*LISTENING"
echo Stop that program, or choose another port ^(also for run_emulator.bat^):
echo     set NASAB_PORT=8301
goto fail
:port_free

rem ---- 6. serve ------------------------------------------------------------------
if defined QUEUE powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath 'php' -ArgumentList 'artisan','queue:work','--tries=1' -WorkingDirectory '%~dp0.' -WindowStyle Minimized"
echo.
echo  Nasab API   http://%SERVE_HOST%:%NASAB_PORT%/api/v1
echo              the Android emulator reaches it as http://10.0.2.2:%NASAB_PORT%/api/v1
echo  Dev logins  password "password":
echo              +218910000000 super admin, +218910000001 branch supervisor, +218910000002 member
if "%SERVE_HOST%"=="0.0.0.0" echo  WARNING     listening on every network interface: anyone on the network can try these logins
echo  Stop it with Ctrl+C or by closing this window.
echo.
php artisan serve --host=%SERVE_HOST% --port=%NASAB_PORT%

:done
endlocal
exit /b 0

:cancelled
echo Cancelled. Nothing was changed.
endlocal
exit /b 1

:no_composer
echo Composer was not found. Install it from https://getcomposer.org and run this again.
goto fail

:no_db
echo Could not reach MySQL or create the database. Check DB_USERNAME and DB_PASSWORD in .env.
goto fail

:usage
echo Unknown option "%BAD_ARG%". Options: setup, reseed, queue, lan ^(described at the top of this file^).
endlocal
exit /b 2

:fail
echo.
echo The backend is not running. Read the messages above.
if not defined NASAB_NO_PAUSE pause
endlocal
exit /b 1

rem ---- subroutines ---------------------------------------------------------------
:read_arg
if /i "%~1"=="setup" set "SETUP_ONLY=1" & exit /b 0
if /i "%~1"=="reseed" set "RESEED=1" & exit /b 0
if /i "%~1"=="queue" set "QUEUE=1" & exit /b 0
if /i "%~1"=="lan" set "SERVE_HOST=0.0.0.0" & exit /b 0
set "BAD_ARG=%~1"
exit /b 0

rem  exit code 0 when some program listens on port %1
:listening
netstat -ano | findstr /R /C:":%~1 .*LISTENING" >nul
exit /b %errorlevel%

rem  exit code 0 when the Nasab API answers on port NASAB_PORT
:health
powershell -NoProfile -ExecutionPolicy Bypass -Command "try { $r = Invoke-RestMethod -TimeoutSec 4 -Uri 'http://127.0.0.1:%NASAB_PORT%/api/v1/health'; if ($r.status -eq 'ok') { exit 0 } } catch { }; exit 1"
exit /b %errorlevel%

rem  start XAMPP's MySQL in its own minimized window and wait until it listens
:start_mysql
if not exist "%XAMPP_DIR%\mysql\bin\mysqld.exe" (
    echo MySQL is not running and XAMPP was not found in %XAMPP_DIR%.
    echo Start MySQL yourself, or set XAMPP_DIR to the XAMPP folder.
    exit /b 1
)
echo [setup] Starting MySQL from XAMPP ^(in a minimized window^)
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%XAMPP_DIR%\mysql\bin\mysqld.exe' -ArgumentList '--defaults-file=%XAMPP_DIR%\mysql\bin\my.ini','--standalone','--console' -WindowStyle Minimized"
set /a TRIES=0
:start_mysql_wait
call :listening %DB_PORT% && exit /b 0
set /a TRIES+=1
if %TRIES% GEQ 40 goto start_mysql_timeout
ping -n 2 127.0.0.1 >nul
goto start_mysql_wait
:start_mysql_timeout
echo MySQL did not start within 40 seconds. Look at its minimized window, or at C:\xampp\mysql\data\mysql_error.log
exit /b 1
