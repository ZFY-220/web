
---

## 📄 服务器初始化脚本

```bash
#!/bin/bash
# init_server.sh - 服务器初始化脚本
# 适用于：CentOS 7/8, Rocky Linux 8/9, AlmaLinux 8/9

set -e

# 颜色输出
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

# 日志函数
log_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# 检查root权限
if [[ $EUID -ne 0 ]]; then
   log_error "请使用root权限运行此脚本"
   exit 1
fi

# 获取系统信息
OS_VERSION=$(cat /etc/os-release | grep -oP '(?<=^VERSION_ID=").*(?=")')
OS_NAME=$(cat /etc/os-release | grep -oP '(?<=^NAME=").*(?=")')

log_info "开始初始化服务器: $(hostname)"
log_info "操作系统: $OS_NAME $OS_VERSION"

# 1. 配置DNS和YUM源
configure_yum() {
    log_info "配置YUM源..."
    
    # 备份原有源
    mkdir -p /etc/yum.repos.d/backup
    mv /etc/yum.repos.d/*.repo /etc/yum.repos.d/backup/ 2>/dev/null || true
    
    # 根据系统版本配置对应源
    if [[ "$OS_NAME" == *"CentOS"* ]]; then
        if [[ "$OS_VERSION" == "7"* ]]; then
            # CentOS 7 使用阿里云源
            curl -o /etc/yum.repos.d/CentOS-Base.repo http://mirrors.aliyun.com/repo/Centos-7.repo
            curl -o /etc/yum.repos.d/epel.repo http://mirrors.aliyun.com/repo/epel-7.repo
        else
            # CentOS 8 使用阿里云源
            curl -o /etc/yum.repos.d/CentOS-Base.repo http://mirrors.aliyun.com/repo/Centos-8.repo
            curl -o /etc/yum.repos.d/epel.repo http://mirrors.aliyun.com/repo/epel-8.repo
        fi
    elif [[ "$OS_NAME" == *"Rocky"* ]] || [[ "$OS_NAME" == *"AlmaLinux"* ]]; then
        # Rocky/AlmaLinux 使用官方源或阿里云
        sed -i 's|^mirrorlist=|#mirrorlist=|g' /etc/yum.repos.d/*.repo
        sed -i 's|^#baseurl=http://dl.rockylinux.org|baseurl=https://mirrors.aliyun.com/rockylinux|g' /etc/yum.repos.d/*.repo 2>/dev/null || true
    fi
    
    yum clean all
    yum makecache
    log_info "YUM源配置完成"
}

# 2. 安装基础工具
install_base_tools() {
    log_info "安装基础工具..."
    
    yum install -y \
        vim \
        wget \
        curl \
        net-tools \
        telnet \
        tree \
        htop \
        iotop \
        iftop \
        lsof \
        unzip \
        zip \
        tar \
        rsync \
        chrony \
        bash-completion \
        bind-utils \
        tcpdump \
        sysstat \
        epel-release
    
    log_info "基础工具安装完成"
}

# 3. 配置时间同步
configure_time() {
    log_info "配置时间同步..."
    
    # 设置时区
    timedatectl set-timezone Asia/Shanghai
    
    # 配置chrony
    cat > /etc/chrony.conf << 'EOF'
server ntp.aliyun.com iburst
server ntp1.aliyun.com iburst
server time1.cloud.tencent.com iburst

driftfile /var/lib/chrony/drift
makestep 1.0 3
rtcsync
logdir /var/log/chrony
EOF
    
    systemctl enable chronyd
    systemctl restart chronyd
    
    # 强制同步时间
    chronyc -a makestep
    
    log_info "时间同步配置完成，当前时间: $(date)"
}

# 4. 关闭防火墙和SELinux（测试环境）
disable_security() {
    log_warn "关闭防火墙和SELinux（仅测试环境）..."
    
    # 关闭防火墙
    systemctl stop firewalld 2>/dev/null || true
    systemctl disable firewalld 2>/dev/null || true
    
    # 关闭SELinux
    setenforce 0 2>/dev/null || true
    sed -i 's/SELINUX=enforcing/SELINUX=disabled/g' /etc/selinux/config
    sed -i 's/SELINUX=permissive/SELINUX=disabled/g' /etc/selinux/config
    
    log_info "防火墙和SELinux已关闭"
}

# 5. 配置SSH（安全加固）
configure_ssh() {
    log_info "配置SSH..."
    
    # 备份原配置
    cp /etc/ssh/sshd_config /etc/ssh/sshd_config.bak.$(date +%Y%m%d)
    
    # 修改SSH配置
    sed -i 's/^#*Port.*/Port 22/' /etc/ssh/sshd_config
    sed -i 's/^#*PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config
    sed -i 's/^#*PasswordAuthentication.*/PasswordAuthentication yes/' /etc/ssh/sshd_config
    sed -i 's/^#*UseDNS.*/UseDNS no/' /etc/ssh/sshd_config
    
    # 重启SSH
    systemctl restart sshd
    
    log_info "SSH配置完成"
}

# 6. 系统优化
system_optimize() {
    log_info "系统优化..."
    
    # 配置sysctl
    cat >> /etc/sysctl.conf << 'EOF'

# 系统优化配置
net.ipv4.tcp_tw_reuse = 1
net.ipv4.tcp_tw_recycle = 0
net.ipv4.tcp_fin_timeout = 30
net.ipv4.tcp_keepalive_time = 1200
net.ipv4.ip_local_port_range = 10000 65000
net.ipv4.tcp_max_syn_backlog = 8192
net.ipv4.tcp_max_tw_buckets = 5000
net.core.somaxconn = 65535
net.core.netdev_max_backlog = 65535
vm.swappiness = 10
fs.file-max = 655360
EOF
    
    sysctl -p
    
    # 配置limits
    cat >> /etc/security/limits.conf << 'EOF'

# 系统优化配置
* soft nofile 655360
* hard nofile 655360
* soft nproc 655360
* hard nproc 655360
EOF
    
    # 配置systemd limits
    mkdir -p /etc/systemd/system.conf.d/
    cat > /etc/systemd/system.conf.d/limits.conf << 'EOF'
[Manager]
DefaultLimitNOFILE=655360
DefaultLimitNPROC=655360
EOF
    
    log_info "系统优化完成"
}

# 7. 配置主机名和hosts
configure_network() {
    log_info "配置网络..."
    
    # 设置主机名（如果提供）
    if [[ -n "$1" ]]; then
        hostnamectl set-hostname "$1"
        log_info "主机名设置为: $1"
    fi
    
    # 配置hosts（示例）
    cat >> /etc/hosts << 'EOF'

# 项目服务器
192.168.51.10 lb-master
192.168.51.11 lb-backup
192.168.51.20 web1
192.168.51.21 web2
192.168.51.22 web3
192.168.51.30 db-proxysql
192.168.51.31 db-master
192.168.51.32 db-slave1
192.168.51.33 db-slave2
192.168.51.40 zabbix-server
192.168.51.50 ansible
192.168.51.100 vip
EOF
    
    log_info "网络配置完成"
}

# 8. 创建目录结构
create_directories() {
    log_info "创建目录结构..."
    
    mkdir -p /data/{www,backup,logs,scripts}
    mkdir -p /var/log/{nginx,mysql,php-fpm}
    
    log_info "目录创建完成"
}

# 9. 安装常用监控工具
install_monitor_tools() {
    log_info "安装监控工具..."
    
    # 安装sar
    yum install -y sysstat
    systemctl enable sysstat
    
    # 安装htop
    yum install -y htop
    
    log_info "监控工具安装完成"
}

# 10. 清理和收尾
cleanup() {
    log_info "清理系统..."
    
    # 清理yum缓存
    yum clean all
    
    # 清空历史记录
    > /root/.bash_history
    
    log_info "初始化完成！建议重启服务器"
}

# 主函数
main() {
    log_info "========== 服务器初始化开始 =========="
    
    configure_yum
    install_base_tools
    configure_time
    disable_security
    configure_ssh
    system_optimize
    configure_network "$1"
    create_directories
    install_monitor_tools
    cleanup
    
    log_info "========== 服务器初始化完成 =========="
    log_info "请执行: reboot 重启服务器"
}

# 执行
main "$@"