#!/bin/bash

# Flask User Management System - Automated Deployment Script
# For Ubuntu Server

set -e

echo "========================================"
echo "Flask User Management System Deployment"
echo "========================================"

# Configuration
APP_DIR="/opt/flask-user-management"
REPO_URL="https://github.com/yourusername/flask-user-management.git"
BRANCH="main"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

# Helper functions
print_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

print_info() {
    echo -e "${YELLOW}[INFO]${NC} $1"
}

# Check if running as root
if [ "$EUID" -eq 0 ]; then
    print_error "Please do not run this script as root"
    exit 1
fi

# Update system
print_info "Updating system packages..."
sudo apt-get update
sudo apt-get upgrade -y

# Install required packages
print_info "Installing required packages..."
sudo apt-get install -y \
    python3-pip \
    python3-venv \
    git \
    nginx \
    postgresql \
    postgresql-contrib \
    supervisor

# Install Docker if not present
if ! command -v docker &> /dev/null; then
    print_info "Installing Docker..."
    curl -fsSL https://get.docker.com -o get-docker.sh
    sudo sh get-docker.sh
    sudo usermod -aG docker $USER
    rm get-docker.sh
fi

# Install Docker Compose if not present
if ! command -v docker-compose &> /dev/null; then
    print_info "Installing Docker Compose..."
    sudo curl -L "https://github.com/docker/compose/releases/latest/download/docker-compose-$(uname -s)-$(uname -m)" -o /usr/local/bin/docker-compose
    sudo chmod +x /usr/local/bin/docker-compose
fi

# Create application directory
print_info "Creating application directory..."
sudo mkdir -p $APP_DIR
sudo chown $USER:$USER $APP_DIR

# Clone or update repository
if [ -d "$APP_DIR/.git" ]; then
    print_info "Updating existing repository..."
    cd $APP_DIR
    git pull origin $BRANCH
else
    print_info "Cloning repository..."
    git clone $REPO_URL $APP_DIR
    cd $APP_DIR
fi

# Create environment file
print_info "Creating environment configuration..."
cat > $APP_DIR/.env << EOF
SECRET_KEY=$(python3 -c "import secrets; print(secrets.token_urlsafe(32))")
DB_USER=flaskuser
DB_PASSWORD=$(python3 -c "import secrets; print(secrets.token_urlsafe(16))")
DB_NAME=flaskapp
DATABASE_URL=postgresql://flaskuser:${DB_PASSWORD}@localhost/flaskapp
EOF

# Setup PostgreSQL
print_info "Setting up PostgreSQL..."
sudo systemctl start postgresql
sudo systemctl enable postgresql

# Create database user and database
sudo -u postgres psql << EOF
CREATE USER flaskuser WITH PASSWORD '${DB_PASSWORD}';
CREATE DATABASE flaskapp OWNER flaskuser;
GRANT ALL PRIVILEGES ON DATABASE flaskapp TO flaskuser;
EOF

# Create Python virtual environment
print_info "Creating Python virtual environment..."
python3 -m venv $APP_DIR/venv
source $APP_DIR/venv/bin/activate

# Install Python dependencies
print_info "Installing Python dependencies..."
pip install --upgrade pip
pip install -r $APP_DIR/requirements.txt

# Setup Gunicorn service
print_info "Setting up Gunicorn service..."
sudo tee /etc/systemd/system/flask-app.service > /dev/null << EOF
[Unit]
Description=Flask User Management System
After=network.target postgresql.service

[Service]
User=$USER
Group=$USER
WorkingDirectory=$APP_DIR
Environment="PATH=$APP_DIR/venv/bin"
EnvironmentFile=$APP_DIR/.env
ExecStart=$APP_DIR/venv/bin/gunicorn --workers 4 --bind 127.0.0.1:8000 run:app
Restart=always

[Install]
WantedBy=multi-user.target
EOF

# Setup Nginx configuration
print_info "Configuring Nginx..."
sudo tee /etc/nginx/sites-available/flask-app > /dev/null << 'EOF'
server {
    listen 80;
    server_name _;

    location /static/ {
        alias /opt/flask-user-management/app/static/;
        expires 30d;
    }

    location / {
        proxy_pass http://127.0.0.1:8000;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection 'upgrade';
        proxy_set_header Host $host;
        proxy_cache_bypass $http_upgrade;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
EOF

# Enable Nginx site
sudo ln -sf /etc/nginx/sites-available/flask-app /etc/nginx/sites-enabled/
sudo rm -f /etc/nginx/sites-enabled/default

# Test Nginx configuration
sudo nginx -t

# Create logs directory
mkdir -p $APP_DIR/logs

# Set proper permissions
sudo chown -R $USER:$USER $APP_DIR

# Start services
print_info "Starting services..."
sudo systemctl daemon-reload
sudo systemctl enable flask-app
sudo systemctl restart flask-app
sudo systemctl restart nginx

# Run database migrations
print_info "Running database initialization..."
source $APP_DIR/venv/bin/activate
python3 -c "from app import create_app, db; app = create_app(); with app.app_context(): db.create_all()"

# Run tests
print_info "Running tests..."
source $APP_DIR/venv/bin/activate
pytest tests/ --cov=app --cov-report=html

# Setup firewall
print_info "Configuring firewall..."
sudo ufw allow 22/tcp
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw --force enable

# Display deployment info
print_success "Deployment completed successfully!"
print_info "Your application should be available at: http://$(curl -s ifconfig.me)"
print_info "Default admin user is created on first registration"
print_info ""
print_info "Useful commands:"
print_info "  - Check service status: sudo systemctl status flask-app"
print_info "  - View logs: sudo journalctl -u flask-app -f"
print_info "  - Restart app: sudo systemctl restart flask-app"
print_info "  - Nginx logs: sudo tail -f /var/log/nginx/error.log"

# Create backup script
print_info "Creating backup script..."
cat > $APP_DIR/backup.sh << 'EOF'
#!/bin/bash
BACKUP_DIR="/backups/flask-app"
DATE=$(date +%Y%m%d_%H%M%S)
mkdir -p $BACKUP_DIR
pg_dump -U flaskuser flaskapp > $BACKUP_DIR/db_$DATE.sql
tar -czf $BACKUP_DIR/app_$DATE.tar.gz /opt/flask-user-management
echo "Backup completed: $BACKUP_DIR"
EOF

chmod +x $APP_DIR/backup.sh

print_success "Setup complete!"