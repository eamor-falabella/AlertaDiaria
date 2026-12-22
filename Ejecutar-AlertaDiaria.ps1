#requires -Version 5.1
[CmdletBinding()]
param(
    [string] $Configuracion = (Join-Path $PSScriptRoot 'configuracion.local.json'),
    [switch] $Publicar
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $Configuracion -PathType Leaf)) {
    throw 'Copia configuracion.ejemplo.json a configuracion.local.json e indica los datos de tu equipo.'
}
$ajustes = Get-Content -LiteralPath $Configuracion -Raw -Encoding UTF8 | ConvertFrom-Json
if (-not $ajustes.Libro -or (-not $ajustes.Hoja -and -not $ajustes.Tabla)) {
    throw 'La configuracion necesita Libro y al menos Hoja o Tabla.'
}
if ($Publicar -and -not $ajustes.Repositorio) {
    throw 'Indica un repositorio privado o interno en la configuracion para usar -Publicar.'
}

$parametros = @{
    Libro = $ajustes.Libro
    CarpetaSalida = Join-Path $env:LOCALAPPDATA 'AlertaDiaria\Extractos'
}
foreach ($clave in 'Hoja', 'Tabla', 'Columnas') {
    if ($ajustes.$clave) { $parametros[$clave] = $ajustes.$clave }
}
if ($Publicar) {
    $parametros.Repositorio = $ajustes.Repositorio
    if ($ajustes.IdAutomatizacion) { $parametros.IdAutomatizacion = $ajustes.IdAutomatizacion }
}

& (Join-Path $PSScriptRoot 'excel/Actualizar-Extracto.ps1') @parametros
