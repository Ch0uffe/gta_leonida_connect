@echo off
setlocal
title Leonida Connect 1.4.0 - install
set "SRC=%~dp0scripts"
rem The VODKA folder: the one this zip was unpacked in, else it is asked for.
set "VODKA=%~dp0.."
if not exist "%VODKA%\scripts\lib\" set "VODKA=%~dp0..\.."

echo.
echo  Leonida Connect 1.4.0 - install
echo  -------------------------------
echo.

if not exist "%SRC%\leonida_connect.luau" goto nosource
if exist "%VODKA%\scripts\lib\" goto found
echo  This zip was not unpacked inside your VODKA folder.
echo  Give the full path of the VODKA folder (the one that holds "scripts" and "plugins").
echo.
set /p "VODKA= VODKA folder: "
if not exist "%VODKA%\scripts\lib\" goto novodka

:found
echo  VODKA folder: %VODKA%
echo.
if exist "%VODKA%\scripts\turf.luau" goto oldversion
copy /Y "%SRC%\leonida_connect.luau" "%VODKA%\scripts\leonida_connect.luau" >nul || goto failed
copy /Y "%SRC%\lib\lc_data.luau" "%VODKA%\scripts\lib\lc_data.luau" >nul || goto failed
copy /Y "%SRC%\lib\lc_ui.luau" "%VODKA%\scripts\lib\lc_ui.luau" >nul || goto failed
copy /Y "%SRC%\lib\lc_base.luau" "%VODKA%\scripts\lib\lc_base.luau" >nul || goto failed
copy /Y "%SRC%\lib\lc_keeper.luau" "%VODKA%\scripts\lib\lc_keeper.luau" >nul || goto failed
copy /Y "%SRC%\lib\lc_controls.luau" "%VODKA%\scripts\lib\lc_controls.luau" >nul || goto failed
copy /Y "%SRC%\lib\lc_goods.luau" "%VODKA%\scripts\lib\lc_goods.luau" >nul || goto failed
copy /Y "%SRC%\lib\lc_drops.luau" "%VODKA%\scripts\lib\lc_drops.luau" >nul || goto failed
copy /Y "%SRC%\lib\lc_buyer.luau" "%VODKA%\scripts\lib\lc_buyer.luau" >nul || goto failed
copy /Y "%SRC%\lib\lc_profile.luau" "%VODKA%\scripts\lib\lc_profile.luau" >nul || goto failed
copy /Y "%SRC%\lib\lc_seller.luau" "%VODKA%\scripts\lib\lc_seller.luau" >nul || goto failed
copy /Y "%SRC%\lib\lc_orders.luau" "%VODKA%\scripts\lib\lc_orders.luau" >nul || goto failed
copy /Y "%SRC%\lib\lc_spots.luau" "%VODKA%\scripts\lib\lc_spots.luau" >nul || goto failed
copy /Y "%SRC%\lib\lc_houses.luau" "%VODKA%\scripts\lib\lc_houses.luau" >nul || goto failed
copy /Y "%SRC%\lib\lc_customers.luau" "%VODKA%\scripts\lib\lc_customers.luau" >nul || goto failed
copy /Y "%SRC%\lib\lc_trouble.luau" "%VODKA%\scripts\lib\lc_trouble.luau" >nul || goto failed
copy /Y "%SRC%\lib\lc_perks.luau" "%VODKA%\scripts\lib\lc_perks.luau" >nul || goto failed
copy /Y "%SRC%\lib\lc_roads_1.luau" "%VODKA%\scripts\lib\lc_roads_1.luau" >nul || goto failed
copy /Y "%SRC%\lib\lc_roads_2.luau" "%VODKA%\scripts\lib\lc_roads_2.luau" >nul || goto failed
if not exist "%VODKA%\scripts\LCFonts\" mkdir "%VODKA%\scripts\LCFonts" || goto failed
copy /Y "%SRC%\LCFonts\*.*" "%VODKA%\scripts\LCFonts\" >nul || goto failed
echo  Leonida Connect is installed: the scripts and the LCFonts folder.
echo.
rem A save of the mod under its first name is carried over (copied, the old file stays).
if exist "%VODKA%\scripts\.data\leonida_connect.json" goto savedone
if not exist "%VODKA%\scripts\.data\turf.json" goto savedone
copy "%VODKA%\scripts\.data\turf.json" "%VODKA%\scripts\.data\leonida_connect.json" >nul || goto savedone
echo  Your earlier save (turf.json) is copied to leonida_connect.json.
echo.
:savedone

rem A drug-inv.asi that is there already (Vice Hustling is installed) is left as it is.
if exist "%VODKA%\plugins\drug-inv.asi" goto helperthere
if not exist "%VODKA%\plugins\.disabled\drug-inv.asi" goto nohelper
echo  Leonida Connect needs the helper plugin drug-inv.asi.
echo  It is there but switched off, in plugins\.disabled. Switching it on moves it to plugins.
echo.
choice /C YN /M " Switch drug-inv.asi on"
if errorlevel 2 goto helperkept
move "%VODKA%\plugins\.disabled\drug-inv.asi" "%VODKA%\plugins\drug-inv.asi" >nul || goto failed
echo  drug-inv.asi is on.
echo.
goto helperok

:nohelper
if not exist "%~dp0plugins\drug-inv.asi" goto nohelperfile
if not exist "%VODKA%\plugins\" mkdir "%VODKA%\plugins" || goto failed
copy "%~dp0plugins\drug-inv.asi" "%VODKA%\plugins\drug-inv.asi" >nul || goto failed
copy /Y "%~dp0plugins\drug-inv-LICENSE.txt" "%VODKA%\plugins\drug-inv-LICENSE.txt" >nul
echo  The helper plugin drug-inv.asi (by sylvester, from the Vice Hustling mod) is installed.
echo.
goto helperok

:nohelperfile
echo  The helper plugin drug-inv.asi is missing from this zip (plugins\drug-inv.asi).
echo  Without it you cannot pay with your cash or BuckMe, and the lockers have no prop.
echo  Unpack the whole zip again, then run install.bat again.
echo.
goto helperok

:helperkept
echo  drug-inv.asi stays off: no payments from your cash or BuckMe, no locker prop.
echo.
goto helperok

:helperthere
echo  The helper plugin drug-inv.asi is there already: it is left as it is.
echo.

:helperok
if not exist "%VODKA%\scripts\InPerpetuity.luau" goto done
echo  The Perpetuity mod opens with F3 too: both menus would show on top of each other.
echo  Its script can be moved to scripts\.disabled. Nothing is deleted; uninstall.bat puts it back.
echo.
choice /C YN /M " Set Perpetuity aside"
if errorlevel 2 goto kept
if exist "%VODKA%\scripts\.disabled\InPerpetuity.luau" goto already
if not exist "%VODKA%\scripts\.disabled\" mkdir "%VODKA%\scripts\.disabled"
move "%VODKA%\scripts\InPerpetuity.luau" "%VODKA%\scripts\.disabled\InPerpetuity.luau" >nul || goto failed
echo  Perpetuity is set aside.
goto done

:already
echo  There is an InPerpetuity.luau in scripts\.disabled already: nothing was moved.
goto done

:kept
echo  Perpetuity stays on. F3 will open both menus.

:done
echo.
echo  Done. Start the game, wait until you can move around, then press F3.
echo.
pause
exit /b 0

:oldversion
echo  An older version of the mod (scripts\turf.luau) is still installed.
echo  Run its uninstall.bat first, then run install.bat again. Nothing was copied.
echo.
pause
exit /b 1

:nosource
echo  The files of the mod are not next to install.bat.
echo  Unpack the whole zip first, then run install.bat again.
echo.
pause
exit /b 1

:novodka
echo.
echo  That folder has no scripts\lib. Nothing was copied.
echo.
pause
exit /b 1

:failed
echo.
echo  A copy failed. Close the game and run install.bat again.
echo.
pause
exit /b 1
