#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [ValidateNotNullOrEmpty()] [string] $Libro,
    [ValidateNotNullOrEmpty()] [string] $Tabla,
    [ValidateNotNullOrEmpty()] [string] $Hoja,
    [Parameter(Mandatory)] [ValidateNotNullOrEmpty()] [string] $CarpetaSalida,
    [string[]] $Columnas,
    [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repositorio,
    [ValidatePattern('^[A-Za-z0-9_-]+$')] [string] $IdAutomatizacion
)

$ErrorActionPreference = 'Stop'
if (-not $Tabla -and -not $Hoja) {
    throw 'Indica el nombre de la hoja con -Hoja o el nombre de la tabla con -Tabla.'
}
if ($IdAutomatizacion -and -not $Repositorio) {
    throw 'Indica el repositorio de la automatizacion con -Repositorio.'
}

function ConvertTo-CampoCsv {
    param([AllowNull()] $Valor)

    if ($null -eq $Valor) { return '""' }
    $cultura = [Globalization.CultureInfo]::InvariantCulture
    $texto = switch ($Valor) {
        { $_ -is [datetime] } { $Valor.ToString('o', $cultura); break }
        { $_ -is [IFormattable] } { $Valor.ToString($null, $cultura); break }
        default { [string] $Valor }
    }
    return '"' + $texto.Replace('"', '""') + '"'
}

$archivoLibro = Get-Item -LiteralPath $Libro
if ($archivoLibro.PSIsContainer -or $archivoLibro.Extension -notin '.xlsx', '.xlsm', '.xlsb') {
    throw 'Indica un archivo de Excel .xlsx, .xlsm o .xlsb.'
}

$directorio = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($CarpetaSalida)
[void] [IO.Directory]::CreateDirectory($directorio)
$fecha = Get-Date -Format 'yyyy-MM-dd'
$destino = Join-Path $directorio "$fecha.csv"
$temporal = Join-Path $directorio ('.' + [guid]::NewGuid() + '.tmp')

$excel = $null
$libroExcel = $null
try {
    $excel = New-Object -ComObject Excel.Application
    $excel.DisplayAlerts = $false
    $excel.EnableEvents = $false
    $excel.AutomationSecurity = 3 # msoAutomationSecurityForceDisable
    $libroExcel = $excel.Workbooks.Open($archivoLibro.FullName, 0, $false)
    if ($libroExcel.ReadOnly) {
        throw 'Excel abrio el libro en modo de solo lectura. Cierra el libro antes de reintentar.'
    }

    $hojas = @($libroExcel.Worksheets | Where-Object { -not $Hoja -or $_.Name -eq $Hoja })
    if ($Hoja -and $hojas.Count -eq 0) { throw "No se encontro la hoja '$Hoja'." }

    $tablas = @(foreach ($hojaExcel in $hojas) {
        foreach ($candidata in $hojaExcel.ListObjects) {
            if ($Tabla -and $candidata.Name -eq $Tabla) {
                $candidata
            } elseif (-not $Tabla -and $candidata.SourceType -in 0, 3) {
                # xlSrcExternal y xlSrcQuery pueden usar una conexion ODBC u OLE DB.
                $candidata
            }
        }
    })
    if ($tablas.Count -eq 0) {
        if ($Tabla) { throw "No se encontro la tabla '$Tabla' entre las hojas seleccionadas." }
        throw "La hoja '$Hoja' debe contener una tabla vinculada a una consulta."
    }
    if ($tablas.Count -gt 1) {
        $nombresTablas = $tablas.Name -join ', '
        throw "Hay varias tablas conectadas en '$Hoja' ($nombresTablas). Indica una con -Tabla."
    }
    $tablaExcel = $tablas[0]
    $nombreTabla = $tablaExcel.Name

    $consulta = $tablaExcel.QueryTable
    if ($null -eq $consulta) { throw "La tabla '$nombreTabla' debe estar vinculada a una consulta." }
    if (-not $consulta.Refresh($false) -or $consulta.Refreshing) {
        throw "Excel no confirmo el refresco de '$nombreTabla'."
    }
    if ($consulta.FetchedRowOverflow) {
        throw 'El resultado supera el limite de filas de la hoja de Excel.'
    }

    $nombres = @($tablaExcel.ListColumns | ForEach-Object { [string] $_.Name })
    $faltantes = @(foreach ($columna in $Columnas) {
        if ($columna -notin $nombres) { $columna }
    })
    if ($faltantes.Count -gt 0) { throw "Columnas inexistentes: $($faltantes -join ', ')." }

    $indices = @(for ($indice = 0; $indice -lt $nombres.Count; $indice++) {
        if (-not $Columnas -or $nombres[$indice] -in $Columnas) { $indice }
    })

    $rango = $tablaExcel.DataBodyRange
    $cantidad = 0
    $valores = $null
    if ($null -ne $rango) {
        $cantidad = $rango.Rows.Count
        $valores = $rango.Value(10) # xlRangeValueDefault conserva los tipos de fecha.
    }

    $escritor = [IO.StreamWriter]::new($temporal, $false, [Text.UTF8Encoding]::new($false))
    try {
        $cabecera = foreach ($indice in $indices) { ConvertTo-CampoCsv $nombres[$indice] }
        $escritor.WriteLine(($cabecera -join ','))
        for ($fila = 0; $fila -lt $cantidad; $fila++) {
            $campos = foreach ($indice in $indices) {
                $valor = $valores
                if ($valores -is [array]) {
                    $valor = $valores.GetValue($fila + $valores.GetLowerBound(0), $indice + $valores.GetLowerBound(1))
                }
                ConvertTo-CampoCsv $valor
            }
            $escritor.WriteLine(($campos -join ','))
        }
    } finally {
        $escritor.Dispose()
    }

    $libroExcel.Save()
    if ([IO.File]::Exists($destino)) {
        [IO.File]::Replace($temporal, $destino, [NullString]::Value)
    } else {
        [IO.File]::Move($temporal, $destino)
    }

} finally {
    try {
        if ($null -ne $libroExcel) { $libroExcel.Close($false) }
    } finally {
        if ($null -ne $excel) { $excel.Quit() }
        if ([IO.File]::Exists($temporal)) { [IO.File]::Delete($temporal) }
    }
}

$resultado = [ordered] @{ Archivo = $destino; Filas = $cantidad; Columnas = $indices.Count }
if ($Repositorio) {
    $parametros = @{ Csv = $destino; Repositorio = $Repositorio }
    if ($IdAutomatizacion) { $parametros.IdAutomatizacion = $IdAutomatizacion }
    $publicacion = & (Join-Path $PSScriptRoot 'Publicar-Extracto.ps1') @parametros
    $resultado.Commit = $publicacion.Commit
    $resultado.TareaCopilot = $publicacion.TareaCopilot
}
[pscustomobject] $resultado
