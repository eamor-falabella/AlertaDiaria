#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [ValidateNotNullOrEmpty()] [string] $Csv,
    [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repositorio,
    [ValidatePattern('^[A-Za-z0-9_-]+$')] [string] $IdAutomatizacion
)

$ErrorActionPreference = 'Stop'
$OutputEncoding = [Text.UTF8Encoding]::new($false)
$archivo = Get-Item -LiteralPath $Csv
if ($archivo.PSIsContainer -or $archivo.Name -notmatch '^\d{4}-\d{2}-\d{2}\.csv$') {
    throw 'Indica el CSV diario generado por Actualizar-Extracto.ps1.'
}
if ($archivo.Length -gt 100MB) {
    throw 'El CSV supera los 100 MiB admitidos por GitHub. Reduce el extracto antes de publicarlo.'
}

$gh = (Get-Command gh -CommandType Application -TotalCount 1).Source
$metaJson = & $gh api --hostname github.com "repos/$Repositorio"
if ($LASTEXITCODE -ne 0) { throw "GitHub CLI no pudo verificar el repositorio '$Repositorio'." }
$meta = $metaJson | ConvertFrom-Json
if ($meta.full_name -ne $Repositorio -or $meta.visibility -notin 'private', 'internal') {
    throw 'La publicacion requiere un repositorio privado o interno autorizado.'
}
if (-not $meta.permissions.push -or $meta.archived) {
    throw 'La cuenta de GitHub CLI requiere permiso de escritura en un repositorio activo.'
}

$ruta = "datos/$($archivo.Name)"
$endpoint = "repos/$Repositorio/contents/$ruta"
$ref = [Uri]::EscapeDataString($meta.default_branch)
$solicitud = @{
    message = "Actualizar extracto $($archivo.BaseName)"
    branch = $meta.default_branch
    content = [Convert]::ToBase64String([IO.File]::ReadAllBytes($archivo.FullName))
}

# Al volver a publicar un dia, la API exige el SHA actual del archivo.
$ErrorActionPreference = 'Continue'
try {
    $respuesta = & $gh api --hostname github.com "${endpoint}?ref=$ref" `
        -H 'Accept: application/vnd.github.object+json' --jq '.sha' 2>&1
    $estado = $LASTEXITCODE
} finally {
    $ErrorActionPreference = 'Stop'
}
if ($estado -eq 0) {
    $solicitud.sha = ([string] $respuesta).Trim()
} elseif (($respuesta -join "`n") -notmatch '\bHTTP 404\b') {
    throw 'GitHub no pudo comprobar la version anterior del extracto.'
}

$commit = $solicitud | ConvertTo-Json -Compress |
    & $gh api --hostname github.com --method PUT $endpoint --input - --jq '.commit.html_url'
if ($LASTEXITCODE -ne 0 -or -not $commit) { throw "GitHub no confirmo la publicacion de '$ruta'." }

$tarea = $null
if ($IdAutomatizacion) {
    $contexto = "Analiza el extracto $ruta de la rama $($meta.default_branch). Commit: $commit"
    $tarea = & $gh api --hostname github.com --method POST `
        "agents/repos/$Repositorio/automations/$IdAutomatizacion/tasks" `
        -H 'X-GitHub-Api-Version: 2026-03-10' -f 'event=manual' -f "context=$contexto" --jq '.task_id'
    if ($LASTEXITCODE -ne 0 -or -not $tarea) {
        throw "CSV publicado en $commit. GitHub no confirmo el inicio de Copilot."
    }
}

[pscustomobject] @{ Commit = $commit; Ruta = $ruta; TareaCopilot = $tarea }
