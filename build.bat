@echo off
rem Builds everything (Release) and runs the unit tests.
rem The test project targets Win64 only.
call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat"
msbuild WebSocket4D.groupproj /t:Build /p:Config=Release /p:Platform=Win64 /v:minimal /nologo || exit /b 1
msbuild Samples\EchoBench\EchoBench.dproj /t:Build /p:Config=Release /p:Platform=Win32 /v:minimal /nologo || exit /b 1
msbuild Samples\DiscordHello\DiscordHello.dproj /t:Build /p:Config=Release /p:Platform=Win32 /v:minimal /nologo || exit /b 1
bin\Win64\Release\WebSocket4D.Tests.exe --exitbehavior:Continue
