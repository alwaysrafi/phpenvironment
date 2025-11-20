#!/bin/bash
set -e

echo "=== RAFA INSTALLER STARTED ==="

# Install Homebrew
if ! command -v brew &> /dev/null; then
  echo "Installing Homebrew..."
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  echo 'eval "$(/opt/homebrew/bin/brew shellenv)"' >> ~/.zprofile
  source ~/.zprofile
else
  echo "Homebrew already installed"
fi

echo "Updating Brew..."
brew update

# Install Apache
echo "Installing Apache..."
brew install httpd
brew services start httpd

# Install MySQL
echo "Installing MySQL..."
brew install mysql
brew services start mysql

# Install PHP versions
echo "Installing PHP versions..."
brew install php@8.3
brew install php@8.2
brew install php@8.1
brew install php@7.4

# Install standalone WP-CLI
echo "Installing WP-CLI..."
sudo rm -f /usr/local/bin/wp || true
curl -O https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar
chmod +x wp-cli.phar
sudo mv wp-cli.phar /usr/local/bin/wp

# Configure WP-CLI memory limit
mkdir -p ~/.wp-cli
cat > ~/.wp-cli/config.yml <<EOF
php:
  ini:
    memory_limit: -1
EOF

# DocumentRoot folder
HTTP_ROOT="$HOME/http"
mkdir -p "$HTTP_ROOT"

# Configure Apache
APACHE_CONF="/opt/homebrew/etc/httpd/httpd.conf"

echo "Configuring Apache DocumentRoot..."
sed -i '' "s#DocumentRoot \".*\"#DocumentRoot \"$HTTP_ROOT\"#g" $APACHE_CONF

# Replace Directory block
sed -i '' '/<Directory "\/Users\/khairulalam\/http">/,/<\/Directory>/d' $APACHE_CONF

cat <<EOF >> $APACHE_CONF
<Directory "$HTTP_ROOT">
    AllowOverride All
    Require all granted
</Directory>
EOF

brew services restart httpd

# Create RAFA tool
echo "Creating RAFA CLI..."
mkdir -p ~/rafa

cat > ~/rafa/rafa << 'EOF'
#!/usr/bin/env bash
set -e

HTTP_ROOT="$HOME/http"
MYSQL_USER="root"
MYSQL_PASS=""

switch_php() {
    VERSION=$1
    brew unlink php php@8.3 php@8.2 php@8.1 php@7.4 2>/dev/null || true
    brew link php@$VERSION --overwrite --force

    PHP_LIB="$(brew --prefix php@$VERSION)/lib/httpd/modules/libphp.so"
    sed -i '' '/LoadModule php_module/d' /opt/homebrew/etc/httpd/httpd.conf
    echo "LoadModule php_module $PHP_LIB" >> /opt/homebrew/etc/httpd/httpd.conf

    brew services restart httpd
    php -v
}

install_wp() {
    VERSION="$1"
    SITE="$2"
    SITE_DIR="$HTTP_ROOT/$SITE"
    DB_NAME="$SITE"

    mkdir -p "$SITE_DIR"

    echo "Downloading WordPress..."
    wp core download --version="$VERSION" --path="$SITE_DIR"

    echo "Creating database..."
    mysql -u"$MYSQL_USER" -p"$MYSQL_PASS" -e "CREATE DATABASE IF NOT EXISTS \`$DB_NAME\`;"

    echo "Configuring WordPress..."
    wp config create \
        --path="$SITE_DIR" \
        --dbname="$DB_NAME" \
        --dbuser="$MYSQL_USER" \
        --dbpass="$MYSQL_PASS" \
        --dbhost="127.0.0.1"

    echo "Installing WordPress..."
    wp core install \
        --path="$SITE_DIR" \
        --url="http://localhost/$SITE" \
        --title="$SITE" \
        --admin_user="admin" \
        --admin_password="admin1234" \
        --admin_email="admin@example.com"

    chmod -R 755 "$SITE_DIR"

    echo "✔ Installed at → http://localhost/$SITE"
}

remove_wp() {
    SITE="$1"
    SITE_DIR="$HTTP_ROOT/$SITE"
    CONFIG="$SITE_DIR/wp-config.php"

    if [ -f "$CONFIG" ]; then
        DB_NAME=$(grep DB_NAME "$CONFIG" | cut -d"'" -f4)
    else
        DB_NAME="$SITE"
    fi

    echo "Dropping DB $DB_NAME..."
    mysql -u"$MYSQL_USER" -p"$MYSQL_PASS" \
        -e "DROP DATABASE IF EXISTS \`$DB_NAME\`;"

    echo "Removing folder..."
    rm -rf "$SITE_DIR"

    echo "✔ Removed $SITE (DB = $DB_NAME)"
}

case "$1" in
    start) brew services start mysql; brew services start httpd ;;
    stop) brew services stop httpd; brew services stop mysql ;;
    restart) brew services restart mysql; brew services restart httpd ;;
    php) switch_php "$2" ;;
    install)
        if [ "$2" = "wp" ]; then install_wp "$3" "$4"; fi ;;
    remove)
        if [ "$2" = "wp" ]; then remove_wp "$3"; fi ;;
    list) ls "$HTTP_ROOT" ;;
    url)
        echo "http://localhost/$2"
        echo "http://localhost/$2/wp-admin" ;;
    *) echo "Usage: rafa ..." ;;
esac
EOF

chmod +x ~/rafa/rafa
echo 'export PATH="$HOME/rafa:$PATH"' >> ~/.zprofile
source ~/.zprofile

echo "=== RAFA INSTALLED SUCCESSFULLY ==="
echo "Try: rafa"
