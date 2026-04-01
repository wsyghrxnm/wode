@echo off
chcp 65001 >nul
echo ==============================================
echo          🚀 Flask 项目 一键自动部署
echo              小白专用 · 全自动运行
echo ==============================================
echo.

echo 1️⃣ 检查Python环境...
python --version >nul 2>&1
if errorlevel 1 (
    echo ❌ 未安装Python，请先安装Python3.9+
    pause
    exit
)

echo 2️⃣ 创建虚拟环境...
python -m venv venv

echo 3️⃣ 激活虚拟环境...
call venv\Scripts\activate

echo 4️⃣ 安装所有依赖...
pip install -r requirements.txt

echo 5️⃣ 设置环境变量...
set FLASK_ENV=development
set SECRET_KEY=auto-deploy-key-2026
set DATABASE_URL=sqlite:///db.sqlite3

echo 6️⃣ 初始化数据库...
python -c "from app import create_app, db; app = create_app(); app.app_context().push(); db.create_all(); print('✅ 数据库创建成功')"

echo.
echo ==============================================
echo          🎉 部署完成！正在启动项目...
echo ==============================================
echo.

echo 🌍 访问地址：http://127.0.0.1:5000
echo.

start http://127.0.0.1:5000
python run.py

pause