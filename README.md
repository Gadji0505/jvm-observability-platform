# Автоматизированная платформа Observability для JVM-приложений в K8s

Платформа развертывает инфраструктуру сбора метрик (Prometheus + Grafana + OpenTelemetry) и позволяет в автоматическом режиме контейнеризировать и деплоить любые сторонние Java-приложения.

## Структура репозитория
* `universal-deploy.ps1` — "всеядный" PowerShell скрипт оркестрации сборки (Maven) и деплоя в Kubernetes Kind.
* `/jvm-app/` — директория с глобальным Java-агентом OpenTelemetry.

## Как запустить всё заново с нуля:
1. Клонируйте этот репозиторий в папку `C:\observability\`
2. Откройте PowerShell от имени Администратора.
3. Запустите деплой любого проекта одной командой (скрипт сам всё скачает, соберет, настроит Dockerfile, K8s манифесты и исправит сетевые баги):

```powershell
.\universal-deploy.ps1 -RepoUrl "[https://github.com/codecentric/spring-boot-admin](https://github.com/codecentric/spring-boot-admin)" -AppName "spring-boot-admin" -Port 8083

---

### Шаг 3. Инициализируем Git и отправляем на GitHub

Теперь открывай PowerShell, переходи в корень проекта и выполняй стандартные команды отправки кода:

```powershell
# 1. Переходим в корень
cd C:\observability

# 2. Инициализируем Git-репозиторий в этой папке
git init

# 3. Проверяем, что зацепит Git (ты увидишь в списке только скрипт, агент и readme. Тяжелых проектов там НЕ БУДЕТ!)
git status

# 4. Индексируем файлы
git add .

# 5. Делаем первый коммит
git commit -m "feat: добавлена подсистема автоматического деплоя и мониторинга"

# 6. Создаем ветку main
git branch -M main

