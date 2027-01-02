@echo off
rem Builds everything (Release) and runs the unit tests on Win64.
rem TaurusTLS is built from the submodule lib\taurustls: run "git submodule update --init" once.
rem Both packages go to bin\packages, so a TaurusTLS package installed in the IDE stays as it is.
setlocal
call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat"
set PACKAGES=%~dp0bin\packages
set DCC_UnitSearchPath=%PACKAGES%
set OUTPUT=/p:DCC_BplOutput="%PACKAGES%" /p:DCC_DcpOutput="%PACKAGES%" /p:DCC_OutputXMLDocumentation=false
msbuild WebSocket4D.groupproj /t:Build /p:Config=Release /p:Platform=Win64 %OUTPUT% /v:minimal /nologo || exit /b 1
msbuild Samples\EchoBench\EchoBench.dproj /t:Build /p:Config=Release /p:Platform=Win32 /v:minimal /nologo || exit /b 1
msbuild Samples\DiscordHello\DiscordHello.dproj /t:Build /p:Config=Release /p:Platform=Win32 /v:minimal /nologo || exit /b 1
bin\Win64\Release\WebSocket4D.Tests.exe --exitbehavior:Continue
