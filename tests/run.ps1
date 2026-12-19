$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$dll = 'C:\Program Files\obs-studio\bin\64bit\lua51.dll'
if (-not (Test-Path -LiteralPath $dll)) {
    throw "Lua 5.1 DLL not found at $dll. Install Lua 5.1 and run lua tests/suite.lua instead."
}
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class SpellCueLua {
    const string Dll = @"C:\Program Files\obs-studio\bin\64bit\lua51.dll";
    [DllImport(Dll)] public static extern IntPtr luaL_newstate();
    [DllImport(Dll)] public static extern void luaL_openlibs(IntPtr state);
    [DllImport(Dll)] public static extern int luaL_loadfile(IntPtr state, string path);
    [DllImport(Dll)] public static extern int lua_pcall(IntPtr state, int args, int results, int error);
    [DllImport(Dll)] public static extern IntPtr lua_tolstring(IntPtr state, int index, IntPtr length);
    [DllImport(Dll)] public static extern void lua_close(IntPtr state);
}
'@
Push-Location $root
$state = [SpellCueLua]::luaL_newstate()
try {
    [SpellCueLua]::luaL_openlibs($state)
    if ([SpellCueLua]::luaL_loadfile($state, 'tests/suite.lua') -ne 0 -or
        [SpellCueLua]::lua_pcall($state, 0, 0, 0) -ne 0) {
        throw [Runtime.InteropServices.Marshal]::PtrToStringAnsi([SpellCueLua]::lua_tolstring($state, -1, [IntPtr]::Zero))
    }
} finally {
    [SpellCueLua]::lua_close($state)
    Pop-Location
}
