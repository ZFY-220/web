#!/bin/bash
# check_proxysql.sh - ProxySQL健康检查脚本

PROXYSQL_ADMIN_USER="admin"
PROXYSQL_ADMIN_PASS="admin"
PROXYSQL_HOST="127.0.0.1"
PROXYSQL_PORT="6032"
PROXYSQL_MYSQL_PORT="6033"

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

# 检查MySQL命令
check_mysql_client() {
    if ! command -v mysql &> /dev/null; then
        echo -e "${RED}错误: 未找到mysql命令${NC}"
        exit 1
    fi
}

# 检查ProxySQL管理端口
check_admin_port() {
    echo "=== 检查ProxySQL管理端口 ==="
    if nc -z $PROXYSQL_HOST $PROXYSQL_PORT 2>/dev/null; then
        echo -e "${GREEN}✓ 管理端口 $PROXYSQL_PORT 正常${NC}"
    else
        echo -e "${RED}✗ 管理端口 $PROXYSQL_PORT 无法连接${NC}"
        return 1
    fi
}

# 检查ProxySQL MySQL端口
check_mysql_port() {
    echo ""
    echo "=== 检查ProxySQL MySQL端口 ==="
    if nc -z $PROXYSQL_HOST $PROXYSQL_MYSQL_PORT 2>/dev/null; then
        echo -e "${GREEN}✓ MySQL端口 $PROXYSQL_MYSQL_PORT 正常${NC}"
    else
        echo -e "${RED}✗ MySQL端口 $PROXYSQL_MYSQL_PORT 无法连接${NC}"
        return 1
    fi
}

# 检查后端服务器状态
check_backend_servers() {
    echo ""
    echo "=== 后端服务器状态 ==="
    
    mysql -u$PROXYSQL_ADMIN_USER -p$PROXYSQL_ADMIN_PASS -h$PROXYSQL_HOST -P$PROXYSQL_PORT -e "
    SELECT 
        hostgroup,
        srv_host,
        srv_port,
        status,
        ConnUsed,
        ConnFree,
        Queries,
        Latency_us
    FROM stats_mysql_connection_pool;
    " 2>/dev/null
    
    if [[ $? -ne 0 ]]; then
        echo -e "${RED}✗ 无法获取后端服务器状态${NC}"
        return 1
    fi
    
    # 检查是否有OFFLINE或SHUNNED的服务器
    local offline_count=$(mysql -u$PROXYSQL_ADMIN_USER -p$PROXYSQL_ADMIN_PASS -h$PROXYSQL_HOST -P$PROXYSQL_PORT -e "
    SELECT COUNT(*) FROM stats_mysql_connection_pool WHERE status != 'ONLINE';
    " 2>/dev/null | tail -1)
    
    if [[ "$offline_count" -gt 0 ]]; then
        echo ""
        echo -e "${YELLOW}警告: 有 $offline_count 台服务器不在线${NC}"
    else
        echo ""
        echo -e "${GREEN}✓ 所有后端服务器正常${NC}"
    fi
}

# 检查查询路由规则
check_query_rules() {
    echo ""
    echo "=== 查询路由规则 ==="
    
    mysql -u$PROXYSQL_ADMIN_USER -p$PROXYSQL_ADMIN_PASS -h$PROXYSQL_HOST -P$PROXYSQL_PORT -e "
    SELECT rule_id, active, match_pattern, destination_hostgroup, apply 
    FROM mysql_query_rules 
    WHERE active=1;
    " 2>/dev/null
}

# 检查查询统计
check_query_stats() {
    echo ""
    echo "=== 查询统计（Top 10） ==="
    
    mysql -u$PROXYSQL_ADMIN_USER -p$PROXYSQL_ADMIN_PASS -h$PROXYSQL_HOST -P$PROXYSQL_PORT -e "
    SELECT 
        hostgroup,
        LEFT(digest_text, 50) as query,
        count_star,
        sum_time/1000 as total_ms
    FROM stats_mysql_query_digest 
    ORDER BY count_star DESC 
    LIMIT 10;
    " 2>/dev/null
}

# 测试读写分离
test_read_write_split() {
    echo ""
    echo "=== 测试读写分离 ==="
    
    # 测试读操作
    echo "测试读操作 (SELECT):"
    local read_result=$(mysql -u$PROXYSQL_ADMIN_USER -p$PROXYSQL_ADMIN_PASS -h$PROXYSQL_HOST -P$PROXYSQL_PORT -e "
    SELECT hostgroup, Queries FROM stats_mysql_connection_pool WHERE hostgroup=20;
    " 2>/dev/null | tail -1)
    echo "  从库查询次数: $read_result"
    
    # 测试写操作（如果提供了应用用户）
    echo ""
    echo "测试写操作需要应用用户，请手动测试:"
    echo "  mysql -uapp_user -p -h$PROXYSQL_HOST -P$PROXYSQL_MYSQL_PORT -e 'INSERT ...'"
}

# 检查全局变量
check_global_variables() {
    echo ""
    echo "=== 关键全局变量 ==="
    
    mysql -u$PROXYSQL_ADMIN_USER -p$PROXYSQL_ADMIN_PASS -h$PROXYSQL_HOST -P$PROXYSQL_PORT -e "
    SELECT variable_name, variable_value 
    FROM global_variables 
    WHERE variable_name IN (
        'mysql-monitor_username',
        'mysql-monitor_password',
        'mysql-threads',
        'mysql-max_connections'
    );
    " 2>/dev/null
}

# 检查错误日志
check_error_log() {
    echo ""
    echo "=== 最近错误日志 ==="
    
    if [[ -f /var/lib/proxysql/proxysql.log ]]; then
        tail -20 /var/lib/proxysql/proxysql.log | grep -i "error\|warning" || echo "无最近错误"
    else
        echo "日志文件不存在"
    fi
}

# 性能检查
performance_check() {
    echo ""
    echo "=== 性能指标 ==="
    
    # 连接数
    echo "当前连接数:"
    mysql -u$PROXYSQL_ADMIN_USER -p$PROXYSQL_ADMIN_PASS -h$PROXYSQL_HOST -P$PROXYSQL_PORT -e "
    SELECT 
        SUM(ConnUsed) as used_connections,
        SUM(ConnFree) as free_connections
    FROM stats_mysql_connection_pool;
    " 2>/dev/null
    
    # 查询缓存
    echo ""
    echo "查询缓存状态:"
    mysql -u$PROXYSQL_ADMIN_USER -p$PROXYSQL_ADMIN_PASS -h$PROXYSQL_HOST -P$PROXYSQL_PORT -e "
    SELECT 
        Variable_Name, 
        Variable_Value 
    FROM stats_mysql_global 
    WHERE Variable_Name LIKE 'Query_Cache%';
    " 2>/dev/null
}

# 生成报告
generate_report() {
    echo ""
    echo "=========================================="
    echo "           ProxySQL 健康检查报告"
    echo "=========================================="
    echo "检查时间: $(date)"
    echo "ProxySQL版本: $(mysql -u$PROXYSQL_ADMIN_USER -p$PROXYSQL_ADMIN_PASS -h$PROXYSQL_HOST -P$PROXYSQL_PORT -e 'SELECT version();' 2>/dev/null | tail -1)"
    echo ""
    
    check_admin_port
    check_mysql_port
    check_backend_servers
    check_query_rules
    check_query_stats
    check_global_variables
    performance_check
    check_error_log
    
    echo ""
    echo "=========================================="
    echo "检查完成"
    echo "=========================================="
}

# 主函数
main() {
    check_mysql_client
    generate_report
}

# 执行
main