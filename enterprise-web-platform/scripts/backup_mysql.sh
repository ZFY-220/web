#!/bin/bash
# backup_mysql.sh - MySQL备份脚本
# 支持：全量备份、增量备份(binlog)、自动清理

# 配置
BACKUP_DIR="/backup/mysql"
BACKUP_USER="backup"
BACKUP_PASS="Backup@123"
MYSQL_HOST="192.168.51.31"  # 主库IP
MYSQL_PORT="3306"
DATABASES="wordpress"       # 要备份的数据库，多个用空格分隔
RETENTION_DAYS=7            # 保留天数

# 日期
DATE=$(date +%Y%m%d_%H%M%S)
DAY=$(date +%Y%m%d)

# 颜色
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

# 日志函数
log_info() {
    echo -e "${GREEN}[INFO]${NC} $(date '+%Y-%m-%d %H:%M:%S') - $1"
    echo "[INFO] $(date '+%Y-%m-%d %H:%M:%S') - $1" >> $BACKUP_DIR/backup.log
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $(date '+%Y-%m-%d %H:%M:%S') - $1"
    echo "[WARN] $(date '+%Y-%m-%d %H:%M:%S') - $1" >> $BACKUP_DIR/backup.log
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $(date '+%Y-%m-%d %H:%M:%S') - $1"
    echo "[ERROR] $(date '+%Y-%m-%d %H:%M:%S') - $1" >> $BACKUP_DIR/backup.log
}

# 创建备份目录
mkdir -p $BACKUP_DIR/{full,incremental,scripts}

# 全量备份
full_backup() {
    log_info "开始全量备份..."
    
    local backup_file="$BACKUP_DIR/full/full_${DATE}.sql.gz"
    
    # 使用mysqldump进行全量备份
    mysqldump \
        -h$MYSQL_HOST \
        -P$MYSQL_PORT \
        -u$BACKUP_USER \
        -p$BACKUP_PASS \
        --single-transaction \
        --master-data=2 \
        --databases $DATABASES \
        --triggers \
        --routines \
        --events \
        2>/dev/null | gzip > $backup_file
    
    if [[ $? -eq 0 ]]; then
        local size=$(du -h $backup_file | cut -f1)
        log_info "全量备份完成: $backup_file (大小: $size)"
        
        # 创建最新备份链接
        ln -sf $backup_file $BACKUP_DIR/full/latest.sql.gz
        
        # 记录binlog位置
        mysql -h$MYSQL_HOST -P$MYSQL_PORT -u$BACKUP_USER -p$BACKUP_PASS -e "SHOW MASTER STATUS\G" > $BACKUP_DIR/full/binlog_pos_${DATE}.txt 2>/dev/null
        
        return 0
    else
        log_error "全量备份失败"
        return 1
    fi
}

# 增量备份（备份binlog）
incremental_backup() {
    log_info "开始增量备份(binlog)..."
    
    local binlog_dir="/var/lib/mysql"
    local incr_dir="$BACKUP_DIR/incremental/$DAY"
    
    mkdir -p $incr_dir
    
    # 复制当天产生的binlog
    find $binlog_dir -name "binlog.*" -mtime -1 -exec cp {} $incr_dir/ \;
    
    # 刷新binlog，生成新的日志文件
    mysql -h$MYSQL_HOST -P$MYSQL_PORT -u$BACKUP_USER -p$BACKUP_PASS -e "FLUSH LOGS" 2>/dev/null
    
    local count=$(ls -1 $incr_dir/binlog.* 2>/dev/null | wc -l)
    log_info "增量备份完成: $count 个binlog文件"
}

# 物理备份（使用xtrabackup，可选）
physical_backup() {
    log_info "开始物理备份(XtraBackup)..."
    
    if ! command -v xtrabackup &> /dev/null; then
        log_warn "XtraBackup未安装，跳过物理备份"
        return 1
    fi
    
    local backup_dir="$BACKUP_DIR/full/physical_${DATE}"
    
    xtrabackup \
        --backup \
        --target-dir=$backup_dir \
        --host=$MYSQL_HOST \
        --port=$MYSQL_PORT \
        --user=$BACKUP_USER \
        --password=$BACKUP_PASS \
        --parallel=4 \
        --compress \
        2>> $BACKUP_DIR/backup.log
    
    if [[ $? -eq 0 ]]; then
        log_info "物理备份完成: $backup_dir"
    else
        log_error "物理备份失败"
    fi
}

# 清理旧备份
cleanup_old_backups() {
    log_info "清理${RETENTION_DAYS}天前的备份..."
    
    # 清理旧的全量备份
    find $BACKUP_DIR/full -name "full_*.sql.gz" -mtime +$RETENTION_DAYS -delete
    
    # 清理旧的增量备份
    find $BACKUP_DIR/incremental -type d -mtime +$RETENTION_DAYS -exec rm -rf {} \; 2>/dev/null || true
    
    # 清理旧的binlog位置记录
    find $BACKUP_DIR/full -name "binlog_pos_*.txt" -mtime +$RETENTION_DAYS -delete
    
    log_info "清理完成"
}

# 备份验证
verify_backup() {
    log_info "验证备份文件..."
    
    local latest_backup="$BACKUP_DIR/full/latest.sql.gz"
    
    if [[ ! -f "$latest_backup" ]]; then
        log_error "备份文件不存在"
        return 1
    fi
    
    # 检查文件大小（至少1MB）
    local size=$(stat -c%s "$latest_backup")
    if [[ $size -lt 1048576 ]]; then
        log_warn "备份文件过小: $size bytes"
        return 1
    fi
    
    # 尝试解压并检查头部
    if gunzip -t "$latest_backup" 2>/dev/null; then
        log_info "备份文件验证通过"
        return 0
    else
        log_error "备份文件损坏"
        return 1
    fi
}

# 发送通知（可选）
send_notification() {
    local status=$1
    local message=$2
    
    # 这里可以添加邮件、钉钉、企业微信通知
    # 示例：写入状态文件
    echo "{\"date\":\"$DATE\",\"status\":\"$status\",\"message\":\"$message\"}" > $BACKUP_DIR/last_backup_status.json
}

# 生成备份报告
generate_report() {
    local report_file="$BACKUP_DIR/report_${DAY}.txt"
    
    cat > $report_file << EOF
MySQL备份报告
================
备份日期: $(date)
备份类型: $BACKUP_TYPE
备份文件: $(ls -lh $BACKUP_DIR/full/*.sql.gz 2>/dev/null | tail -1)
磁盘使用: $(df -h $BACKUP_DIR | tail -1)
备份大小: $(du -sh $BACKUP_DIR 2>/dev/null | cut -f1)

最近备份列表:
$(ls -lt $BACKUP_DIR/full/*.sql.gz 2>/dev/null | head -5)
EOF
    
    log_info "备份报告已生成: $report_file"
}

# 主函数
main() {
    BACKUP_TYPE=${1:-full}  # 默认全量备份
    
    log_info "========== MySQL备份开始 =========="
    log_info "备份类型: $BACKUP_TYPE"
    
    case $BACKUP_TYPE in
        full)
            full_backup
            ;;
        incremental)
            incremental_backup
            ;;
        physical)
            physical_backup
            ;;
        all)
            full_backup
            incremental_backup
            ;;
        *)
            echo "用法: $0 [full|incremental|physical|all]"
            exit 1
            ;;
    esac
    
    # 验证和清理
    verify_backup
    cleanup_old_backups
    generate_report
    
    log_info "========== MySQL备份完成 =========="
}

# 执行
main "$@"