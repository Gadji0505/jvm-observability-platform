# universal-deploy.ps1
# Usage: .\universal-deploy.ps1 -RepoUrl "https://github.com/..." -AppName "myapp" -Port 8082

param(
    [string]$RepoUrl,
    [string]$AppName,
    [int]$Port = 8082
)

$workDir = "C:\observability\$AppName"

Write-Host "=== Step 1: Cloning repository ===" -ForegroundColor Cyan
if (Test-Path $workDir) {
    Write-Host "Folder $workDir already exists. Pulling latest code..." -ForegroundColor Yellow
    cd $workDir
    git pull
} else {
    git clone $RepoUrl $workDir
    cd $workDir
}

Write-Host "=== Step 2: Building JAR package ===" -ForegroundColor Cyan
mvn clean package -DskipTests
if ($LASTEXITCODE -ne 0) {
    Write-Host "ERROR: mvn package failed" -ForegroundColor Red
    exit 1
}

Write-Host "=== Step 3: Copying OTel Agent ===" -ForegroundColor Cyan
if (-not (Test-Path "C:\observability\jvm-app\otel-agent.jar")) {
    Write-Host "ERROR: Agent C:\observability\jvm-app\otel-agent.jar not found!" -ForegroundColor Red
    exit 1
}
Copy-Item "C:\observability\jvm-app\otel-agent.jar" "$workDir\otel-agent.jar"

Write-Host "=== Step 4: Smart scanning for executable Spring Boot JAR ===" -ForegroundColor Cyan
# Находим все JAR-файлы в папках сборки target, исключая фронтенд-модули
$allJars = Get-ChildItem -Path . -Filter *.jar -Recurse | 
           Where-Object { $_.FullName -notmatch "node_modules" -and $_.FullName -match "target" }

$jarTargetFile = $null

# Подключаем сборку .NET для работы с zip/jar без распаковки на диск
Add-Type -AssemblyName System.IO.Compression.FileSystem

foreach ($jar in $allJars) {
    try {
        $zip = [System.IO.Compression.ZipFile]::OpenRead($jar.FullName)
        # Настоящий исполняемый fat-jar от Spring Boot обязательно содержит внутренний загрузчик классов loader
        $isExecutable = $zip.Entries | Where-Object { $_.FullName -match "org/springframework/boot/loader/" }
        $zip.Dispose()

        if ($isExecutable) {
            $jarTargetFile = $jar
            break # Исполняемый архив найден, прерываем цикл поиска
        }
    } catch {
        # Если файл поврежден или заблокирован — просто пропускаем его
    }
}

# Резервный вариант: если структура Spring Boot Loader не нашлась (например, проект использует другой плагин), 
# берем самый большой jar-файл из target как это было раньше
if ($null -eq $jarTargetFile) {
    Write-Host "Spring Boot Loader structure not found. Falling back to largest JAR filter..." -ForegroundColor Yellow
    $jarTargetFile = $allJars | Sort-Object Length -Descending | Select-Object -First 1
}

if ($null -eq $jarTargetFile) {
    Write-Host "ERROR: Executable JAR file not found in any module!" -ForegroundColor Red
    exit 1
}

$sizeMb = [Math]::Round($jarTargetFile.Length / 1MB, 2)
$appJarName = $jarTargetFile.Name
Write-Host "Found target app: $appJarName Size: $sizeMb MB" -ForegroundColor Green

# Копируем чистый файл в корень Docker-контекста под стандартным именем app.jar
Copy-Item $jarTargetFile.FullName "$workDir\app.jar"

# Формируем Dockerfile из безопасного массива строк
$dfContent = @(
    "FROM eclipse-temurin:21-jre-alpine",
    "WORKDIR /app",
    "COPY otel-agent.jar /app/otel-agent.jar",
    "COPY app.jar /app/app.jar",
    "EXPOSE 8080",
    'ENTRYPOINT ["java", "-javaagent:/app/otel-agent.jar", "-Xms256m", "-Xmx512m", "-XX:+UseG1GC", "-XX:+UseContainerSupport", "-jar", "/app/app.jar"]'
)
$dfContent | Out-File -FilePath "$workDir\Dockerfile" -Encoding utf8

Write-Host "=== Step 5: Building Docker image ===" -ForegroundColor Cyan
docker build -t "${AppName}:1.0" .

Write-Host "=== Step 6: Loading image into kind ===" -ForegroundColor Cyan
kind load docker-image "${AppName}:1.0" --name observability

Write-Host "=== Step 7: Creating deployment.yaml ===" -ForegroundColor Cyan
$deployContent = @(
    "apiVersion: apps/v1",
    "kind: Deployment",
    "metadata:",
    "  name: $AppName",
    "  namespace: app",
    "spec:",
    "  replicas: 1",
    "  selector:",
    "    matchLabels:",
    "      app: $AppName",
    "  template:",
    "    metadata:",
    "      labels:",
    "        app: $AppName",
    "    spec:",
    "      containers:",
    "        - name: app",
    "          image: ${AppName}:1.0",
    "          imagePullPolicy: Never",
    "          resources:",
    "            requests:",
    "              memory: `"512Mi`"",
    "              cpu: `"250m`"",
    "            limits:",
    "              memory: `"1024Mi`"",
    "              cpu: `"1000m`"",
    "          env:",
    "            - name: OTEL_SERVICE_NAME",
    "              value: `"$AppName`"",
    "            - name: OTEL_EXPORTER_OTLP_ENDPOINT",
    "              value: `"http://otel-collector-opentelemetry-collector.monitoring.svc.cluster.local:4317`"",
    "            - name: OTEL_EXPORTER_OTLP_PROTOCOL",
    "              value: `"grpc`"",
    "            - name: OTEL_METRICS_EXPORTER",
    "              value: `"otlp`"",
    "          ports:",
    "            - containerPort: 8080",
    "---",
    "apiVersion: v1",
    "kind: Service",
    "metadata:",
    "  name: $AppName",
    "  namespace: app",
    "spec:",
    "  selector:",
    "    app: $AppName",
    "  ports:",
    "    - port: 8080",
    "      targetPort: 8080"
)
$deployContent | Out-File -FilePath "$workDir\deployment.yaml" -Encoding utf8

Write-Host "=== Step 8: Deploying to Kubernetes ===" -ForegroundColor Cyan
kubectl apply -f "$workDir\deployment.yaml"

Write-Host "=== Step 9: Waiting for pod readiness ===" -ForegroundColor Cyan
$attempts = 0
do {
    Start-Sleep -Seconds 5
    $attempts++
    $status = kubectl get pods -n app -l app=$AppName -o jsonpath='{.items[0].status.phase}' 2>$null
    Write-Host "Attempt $attempts/30: status = $status"
} while ($status -ne "Running" -and $attempts -lt 30)

Write-Host ""
Write-Host "======================================" -ForegroundColor Green
Write-Host "SUCCESS! $AppName deployed!" -ForegroundColor Green
Write-Host "======================================" -ForegroundColor Green
Write-Host "Run port-forward command:"
Write-Host "kubectl port-forward --address 127.0.0.1 svc/$AppName ${Port}:8080 -n app"
Write-Host ""
Write-Host "Open in browser: http://127.0.0.1:$Port"
Write-Host "Prometheus metrics: jvm_memory_used_bytes{service_name=`"$AppName`"}"
Write-Host "======================================" -ForegroundColor Green