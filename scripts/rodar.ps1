# Sobe o Processamento (:8002) e a Galeria (:8001). Ctrl+C encerra os dois.
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")

$py = if (Test-Path ".venv\Scripts\python.exe") { ".venv\Scripts\python.exe" } else { "python" }

$proc = Start-Process -FilePath $py -ArgumentList "-m", "uvicorn", "processing_service.main:app", "--port", "8002" -NoNewWindow -PassThru

for ($i = 0; $i -lt 50; $i++) {
    try {
        Invoke-WebRequest -UseBasicParsing http://localhost:8002/health | Out-Null
        break
    } catch {
        Start-Sleep -Milliseconds 200
    }
}

$gal = Start-Process -FilePath $py -ArgumentList "-m", "uvicorn", "gallery_service.main:app", "--host", "0.0.0.0", "--port", "8001" -NoNewWindow -PassThru

Write-Host "Processamento: http://localhost:8002"
Write-Host "Galeria neste PC: http://localhost:8001/app"
Write-Host "Na rede local, acesse http://<IP-DESTE-PC>:8001/app (descubra o IPv4 com ipconfig)."
try {
    Wait-Process -Id $proc.Id, $gal.Id
} finally {
    Stop-Process -Id $proc.Id, $gal.Id -ErrorAction SilentlyContinue
}
