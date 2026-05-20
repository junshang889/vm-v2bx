#!/bin/bash

# ========================================================
# V2bX 多站点进程独立部署一键脚本 (2026 最新企业级分流版)
# ========================================================

export LANG=en_US.UTF-8

GREEN="\033[32m"
RED="\033[31m"
YELLOW="\033[33m"
BLUE="\033[36m"
PLAIN="\033[0m"

echo -e "${BLUE}==================================================${PLAIN}"
echo -e "${GREEN}    V2bX 多站点多进程独立运行管理脚本 (支持无限多开)${PLAIN}"
echo -e "${BLUE}==================================================${PLAIN}"

# 检查当前已安装的站点服务
list_sites() {
    echo -e "\n${YELLOW}[当前服务器已运行的 V2bX 站点列表]:${PLAIN}"
    echo -e "--------------------------------------------------"
    printf "%-15s %-25s %-12s\n" "服务名称" "对接站点后台" "状态"
    echo -e "--------------------------------------------------"
    
    # 检查原生默认服务
    if [ -f /etc/V2bX/config.json ]; then
        local_host=$(grep -Po '"ApiHost":\s*"\K[^"]+' /etc/V2bX/config.json | head -n1)
        status=$(systemctl is-active V2bX.service 2>/dev/null)
        printf "%-15s %-25s %-12s\n" "V2bX (默认站)" "$local_host" "[$status]"
    fi

    # 检查多开服务
    for service_file in /etc/systemd/system/V2bX_site_*.service; do
        if [ -f "$service_file" ]; then
            srv_name=$(basename "$service_file" .service)
            idx=${srv_name##*_}
            if [ -f "/etc/V2bX/config_site_${idx}.json" ]; then
                local_host=$(grep -Po '"ApiHost":\s*"\K[^"]+' /etc/V2bX/config_site_${idx}.json | head -n1)
                status=$(systemctl is-active $srv_name 2>/dev/null)
                printf "%-15s %-25s %-12s\n" "$srv_name" "$local_host" "[$status]"
            fi
        fi
    done
    echo -e "--------------------------------------------------\n"
}

add_new_site() {
    # 自动计算下一个服务索引
    local next_idx=2
    while [ -f "/etc/V2bX/config_site_${next_idx}.json" ] || [ -f "/etc/systemd/system/V2bX_site_${next_idx}.service" ]; do
        let next_idx++
    done

    echo -e "${YELLOW}开始配置第 [ $next_idx ] 个独立站点服务...${PLAIN}"
    
    read -p "1. 请输入网站后台地址 (例如 https://xiaoxiong888.top): " api_host
    if [ -z "$api_host" ]; then echo -e "${RED}地址不能为空${PLAIN}"; return; fi
    
    read -p "2. 请输入该网站在面板对应的 ApiKey / muKey: " api_key
    if [ -z "$api_key" ]; then echo -e "${RED}ApiKey 不能为空${PLAIN}"; return; fi
    
    read -p "3. 请输入该网站给本服务器分配的 节点ID (NodeID): " node_id
    if [ -z "$node_id" ]; then echo -e "${RED}NodeID 不能为空${PLAIN}"; return; fi

    # 核心资产共享：自动寻找主站已有的真实路径和证书结构
    local cert_file="/etc/V2bX/fullchain.cer"
    local key_file="/etc/V2bX/cert.key"
    local cert_domain="nodehk.ppyun666.cc"
    
    if [ -f /etc/V2bX/config.json ]; then
        cf_domain=$(grep -Po '"CertDomain":\s*"\K[^"]+' /etc/V2bX/config.json | head -n1)
        cf_file=$(grep -Po '"CertFile":\s*"\K[^"]+' /etc/V2bX/config.json | head -n1)
        cf_key=$(grep -Po '"KeyFile":\s*"\K[^"]+' /etc/V2bX/config.json | head -n1)
        [ ! -z "$cf_domain" ] && cert_domain=$cf_domain
        [ ! -z "$cf_file" ] && cert_file=$cf_file
        [ ! -z "$cf_key" ] && key_file=$cf_key
    fi

    # 写入独立的专属 JSON 配置文件
    cat <<EOF > /etc/V2bX/config_site_${next_idx}.json
{
  "Log": {
    "Level": "error",
    "Output": ""
  },
  "Cores": [
    {
      "Type": "sing",
      "Name": "sing_site_${next_idx}",
      "Log": {
        "Level": "error",
        "Timestamp": true
      },
      "NTP": {
        "Enable": true,
        "Server": "ntp.aliyun.com",
        "ServerPort": 0
      },
      "OriginalPath": "/etc/V2bX/sing_origin_site_${next_idx}.json"
    }
  ],
  "Nodes": [
    {
      "Name": "node_site_${next_idx}",
      "Core": "sing",
      "CoreName": "sing_site_${next_idx}",
      "ApiHost": "${api_host}",
      "ApiKey": "${api_key}",
      "NodeID": ${node_id},
      "NodeType": "anytls",
      "Timeout": 30,
      "ListenIP": "::",
      "SendIP": "0.0.0.0",
      "DeviceOnlineMinTraffic": 200,
      "MinReportTraffic": 0,
      "EnableTFO": true,
      "CertConfig": {
        "CertMode": "none",
        "RejectUnknownSni": false,
        "CertDomain": "${cert_domain}",
        "CertFile": "${cert_file}",
        "KeyFile": "${key_file}"
      }
    }
  ]
}
EOF

    # 创建完全隔离的独立 Systemd 进程服务文件
    cat <<EOF > /etc/systemd/system/V2bX_site_${next_idx}.service
[Unit]
Description=V2bX Independent Service Site ${next_idx}
After=network.target nss-lookup.target

[Service]
User=root
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE CAP_NET_RAW
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE CAP_NET_RAW
NoNewPrivileges=true
ExecStart=/usr/local/bin/V2bX -config /etc/V2bX/config_site_${next_idx}.json
Restart=on-failure
RestartSec=10s
LimitNOFILE=infinity

[Install]
WantedBy=multi-user.target
EOF

    # 刷新并激活运行
    systemctl daemon-reload
    systemctl enable V2bX_site_${next_idx}.service
    systemctl start V2bX_site_${next_idx}.service

    echo -e "${GREEN}======== 新站点部署成功！ ========${PLAIN}"
    echo -e "${GREEN}服务系统名称: V2bX_site_${next_idx}${PLAIN}"
    echo -e "${GREEN}配置文件路径: /etc/V2bX/config_site_${next_idx}.json${PLAIN}"
    echo -e "${YELLOW}提示: 请去该面板将节点端口改为专有端口(如 24130、8443等)，严禁与其他站冲突！${PLAIN}"
    echo -e "${GREEN}==================================${PLAIN}"
}

view_logs() {
    list_sites
    read -p "请输入你想查看日志的服务系统名称 (例如 V2bX_site_2): " target_srv
    if [ -z "$target_srv" ]; then return; fi
    echo -e "${YELLOW}正在实时监控 $target_srv 的错误日志 (按 Ctrl+C 退出)...${PLAIN}"
    journalctl -u "$target_srv" -n 30 -f --no-pager
}

delete_site() {
    list_sites
    read -p "请输入你想彻底卸载的服务系统名称 (例如 V2bX_site_2): " del_srv
    if [ -z "$del_srv" ] || [ "$del_srv" = "V2bX" ]; then 
        echo -e "${RED}非法输入或不允许在此删除主站服务。${PLAIN}"
        return
    fi
    
    idx=${del_srv##*_}
    systemctl stop "$del_srv"
    systemctl disable "$del_srv"
    rm -f "/etc/systemd/system/${del_srv}.service"
    rm -f "/etc/V2bX/config_site_${idx}.json"
    rm -f "/etc/V2bX/sing_origin_site_${idx}.json"
    systemctl daemon-reload
    
    echo -e "${GREEN}站点服务 $del_srv 已成功卸载并清除残留文件！${PLAIN}"
}

# 交互主菜单
while true; do
    echo -e "欢迎使用 V2bX 多进程多开管理器："
    echo -e "  ${GREEN}1.${PLAIN} 查看当前运行的全部站点面板"
    echo -e "  ${GREEN}2.${PLAIN} 新增添加一个独立新站点 (第3/4/5...个站)"
    echo -e "  ${GREEN}3.${PLAIN} 实时查看某个特定站点的后端日志"
    echo -e "  ${GREEN}4.${PLAIN} 彻底删除/卸载某个多开站点"
    echo -e "  ${RED}0.${PLAIN} 退出当前脚本"
    echo -e "--------------------------------------------------"
    read -p "请选择操作 [0-4]: " choice
    case $choice in
        1) list_sites ;;
        2) add_new_site ;;
        3) view_logs ;;
        4) delete_site ;;
        0) exit 0 ;;
        *) echo -e "${RED}无效输入，请重新选择！${PLAIN}" ;;
    esac
    echo -e "\n"
done