@echo off
setlocal
title Leonida Connect 1.4.0 - uninstall
set "VODKA=%~dp0.."
if not exist "%VODKA%\scripts\lib\" set "VODKA=%~dp0..\.."

echo.
echo  Leonida Connect 1.4.0 - uninstall
echo  ---------------------------------
echo.

if exist "%VODKA%\scripts\lib\" goto found
echo  Give the full path of the VODKA folder (the one that holds "scripts" and "plugins").
echo.
set /p "VODKA= VODKA folder: "
if not exist "%VODKA%\scripts\lib\" goto novodka

:found
echo  These files will be deleted from %VODKA%\scripts :
echo    leonida_connect.luau
echo    lib\lc_data.luau
echo    lib\lc_ui.luau
echo    lib\lc_base.luau
echo    lib\lc_keeper.luau
echo    lib\lc_controls.luau
echo    lib\lc_goods.luau
echo    lib\lc_drops.luau
echo    lib\lc_buyer.luau
echo    lib\lc_profile.luau
echo    lib\lc_seller.luau
echo    lib\lc_orders.luau
echo    lib\lc_spots.luau
echo    lib\lc_houses.luau
echo    lib\lc_customers.luau
echo    lib\lc_trouble.luau
echo    lib\lc_perks.luau
echo    lib\lc_roads_1.luau
echo    lib\lc_roads_2.luau
echo    LCFonts (the folder)
echo.
choice /C YN /M " Delete Leonida Connect"
if errorlevel 2 goto cancelled

if exist "%VODKA%\scripts\leonida_connect.luau" del "%VODKA%\scripts\leonida_connect.luau"
if exist "%VODKA%\scripts\lib\lc_data.luau" del "%VODKA%\scripts\lib\lc_data.luau"
if exist "%VODKA%\scripts\lib\lc_ui.luau" del "%VODKA%\scripts\lib\lc_ui.luau"
if exist "%VODKA%\scripts\lib\lc_base.luau" del "%VODKA%\scripts\lib\lc_base.luau"
if exist "%VODKA%\scripts\lib\lc_keeper.luau" del "%VODKA%\scripts\lib\lc_keeper.luau"
if exist "%VODKA%\scripts\lib\lc_controls.luau" del "%VODKA%\scripts\lib\lc_controls.luau"
if exist "%VODKA%\scripts\lib\lc_goods.luau" del "%VODKA%\scripts\lib\lc_goods.luau"
if exist "%VODKA%\scripts\lib\lc_drops.luau" del "%VODKA%\scripts\lib\lc_drops.luau"
if exist "%VODKA%\scripts\lib\lc_buyer.luau" del "%VODKA%\scripts\lib\lc_buyer.luau"
if exist "%VODKA%\scripts\lib\lc_profile.luau" del "%VODKA%\scripts\lib\lc_profile.luau"
if exist "%VODKA%\scripts\lib\lc_seller.luau" del "%VODKA%\scripts\lib\lc_seller.luau"
if exist "%VODKA%\scripts\lib\lc_orders.luau" del "%VODKA%\scripts\lib\lc_orders.luau"
if exist "%VODKA%\scripts\lib\lc_spots.luau" del "%VODKA%\scripts\lib\lc_spots.luau"
if exist "%VODKA%\scripts\lib\lc_houses.luau" del "%VODKA%\scripts\lib\lc_houses.luau"
if exist "%VODKA%\scripts\lib\lc_customers.luau" del "%VODKA%\scripts\lib\lc_customers.luau"
if exist "%VODKA%\scripts\lib\lc_trouble.luau" del "%VODKA%\scripts\lib\lc_trouble.luau"
if exist "%VODKA%\scripts\lib\lc_perks.luau" del "%VODKA%\scripts\lib\lc_perks.luau"
if exist "%VODKA%\scripts\lib\lc_roads_1.luau" del "%VODKA%\scripts\lib\lc_roads_1.luau"
if exist "%VODKA%\scripts\lib\lc_roads_2.luau" del "%VODKA%\scripts\lib\lc_roads_2.luau"
if exist "%VODKA%\scripts\LCFonts\" rmdir /S /Q "%VODKA%\scripts\LCFonts"
echo  Leonida Connect is deleted.
echo  Your save stays in scripts\.data\leonida_connect.json.
echo  The plugin drug-inv.asi is not touched.

if not exist "%VODKA%\scripts\.disabled\InPerpetuity.luau" goto done
if exist "%VODKA%\scripts\InPerpetuity.luau" goto done
move "%VODKA%\scripts\.disabled\InPerpetuity.luau" "%VODKA%\scripts\InPerpetuity.luau" >nul
echo  Perpetuity is back in place.

:done
echo.
pause
exit /b 0

:cancelled
echo  Nothing was deleted.
echo.
pause
exit /b 0

:novodka
echo.
echo  That folder has no scripts\lib. Nothing was deleted.
echo.
pause
exit /b 1
