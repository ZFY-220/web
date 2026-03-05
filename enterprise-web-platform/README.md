# 企业级高可用Web服务平台

[![Linux](https://img.shields.io/badge/OS-Linux-blue)]()
[![Nginx](https://img.shields.io/badge/Web-Nginx-green)]()
[![MySQL](https://img.shields.io/badge/DB-MySQL-orange)]()
[![ProxySQL](https://img.shields.io/badge/Proxy-ProxySQL-red)]()
[![Zabbix](https://img.shields.io/badge/Monitor-Zabbix-brightgreen)]()
[![Ansible](https://img.shields.io/badge/Auto-Ansible-yellow)]()

&gt; 模拟企业真实场景，构建支持高并发访问的Web服务平台，实现负载均衡、数据库高可用、读写分离、自动化监控和运维自动化。

## 🏗️ 架构设计

![架构图](./docs/architecture/network_topology.png)

### 核心组件

| 层级         | 技术                 | 功能         | 高可用方案        |
| ------------ | -------------------- | ------------ | ----------------- |
| 负载均衡     | HAProxy + Keepalived | 流量分发     | VIP漂移，秒级切换 |
| Web服务      | Nginx + PHP          | 动态页面处理 | 3节点集群         |
| 数据库中间件 | ProxySQL             | 读写分离     | 自动故障转移      |
| 数据库       | MySQL 8.0            | 数据存储     | 1主2从，异步复制  |
| 监控         | Zabbix 6.0           | 全链路监控   | 独立服务器部署    |
| 自动化       | Ansible              | 一键部署     | 批量配置管理      |

## 🚀 快速开始

### 环境要求

- 7台 Linux 服务器（CentOS 7/8 或 Ubuntu 20.04）
- 内存：Web节点2G，数据库节点4G，监控节点4G
- 网络：内网互通

### 一键部署

我的GitHub

```
https://github.com/ZFY-220/web
```



```bash

# 配置主机清单
vim ansible/hosts

# 执行自动化部署
cd ansible
ansible-playbook site.yml