#!/bin/sh
# Powered by sdk250
set -e

if [ "$(id -u)" != "0" ]
then
  echo "Must run as root!"
  exit 1
fi

home_path="${0%/*}/Tools"

# esocket 连接的IP(百度系)
SERVER_ADDR='110.242.70.68'

# Allow IP
ALLOW_IP="127.0.0.0/8 \
  10.0.0.0/8 \
  172.16.0.0/12 \
  169.254.0.0/16 \
  224.0.0.0/4 \
  192.168.0.0/16 \
  240.0.0.0/4 \
  255.255.255.255/32 \
  ${SERVER_ADDR}/32"

ALLOW_IPv6="::1/128 \
  fe80::/10"

# 代理指定的目的IP
# 优先级高过 ALLOW_IP
ALLOW_IP_EXCEPT=''

# 放行的局域网主机，其流量完全不经过代理（包括 DNS）
# 优先级高过 ALLOW_IP
ALLOW_IP_SOURCE=''

ENABLE_IPv6=0

# 仅适用于Android系统
PACKAGES="/data/system/packages.list"

# 在 Android 系统中的需要放行的应用的包名
ALLOW_PACKAGES="com.android.bankabc \
  com.nasoft.socmark \
  com.v2ray.ang \
  com.tmri.app.main"

# 同上，不过是针对放行UDP
ALLOW_UDP_PACKAGES="com.tencent.tmgp.pubgmhd \
  com.tencent.tmgp.sgame \
  com.miHoYo.Yuanshen"

# 适用于 Linux，需要放行的UID
ALLOW_ALL_UID=''

# UDP 放行
ALLOW_UDP_UID=''

# 放行本机DNS
ALLOW_LOCAL_DNS=0

# 放行热点DNS
ALLOW_REMOTE_DNS=0

# 放行本机UDP
ALLOW_LOCAL_UDP=0

# 放行本机TCP
ALLOW_LOCAL_TCP=0

# 放行热点UDP
ALLOW_REMOTE_UDP=0

# 放行热点TCP
ALLOW_REMOTE_TCP=0

# 放行 WiFi
ALLOW_WLAN=0

# 需要放行的网卡，添加 wlan+ 进入可以放行Wifi
ALLOW_LOOKUP='tun+ lo'

# Be care for using
ALLOW_UID=0

ALLOW_PORT=20822
TCP_PORT=20802

# x 模式下是否同时启动 esocket。
# 仅当 xray 配置中有出站指向 127.0.0.1:${TCP_PORT} 时才需要，否则设为 0
XRAY_THREAD_SOCKET=0
TPROXY_PORT=20801
MARK=10086
GID=3004
TUNDEV='tunDev'
TABLE=101
PREF=100
TUN_ADDR='172.24.0.1/30'
WAIT_TIME=3

# 启动时保存到 .uid；关闭时从 .uid 读回的变量
# 关闭必须使用启动时的值，否则启动后修改了脚本会导致规则删不掉、进程残留。
# ALLOW_ALL_UID / ALLOW_UDP_UID 由 find_uid 单独写入，读取时另外处理。
CONFIG_VARS="SERVER_ADDR \
  ALLOW_IP \
  ALLOW_IPv6 \
  ALLOW_IP_EXCEPT \
  ALLOW_IP_SOURCE \
  ENABLE_IPv6 \
  PACKAGES \
  ALLOW_PACKAGES \
  ALLOW_UDP_PACKAGES \
  ALLOW_LOCAL_DNS \
  ALLOW_REMOTE_DNS \
  ALLOW_LOCAL_UDP \
  ALLOW_LOCAL_TCP \
  ALLOW_REMOTE_UDP \
  ALLOW_REMOTE_TCP \
  ALLOW_WLAN \
  ALLOW_LOOKUP \
  ALLOW_UID \
  ALLOW_PORT \
  TCP_PORT \
  XRAY_THREAD_SOCKET \
  TPROXY_PORT \
  MARK \
  GID \
  TUNDEV \
  TABLE \
  PREF \
  TUN_ADDR \
  WAIT_TIME"

echo_v()
{
  eval "local value=\"\$${1}\""
  echo "${1}=${value}" >> ${home_path}/.uid
}

generate_uid()
{
  printf '%s\n%s\n\n' \
    '# This file is automatical genrated by `mlk.sh`' \
    '# DO NOT edit it' > ${home_path}/.uid

  printf 'ALLOW_ALL_UID=' >> ${home_path}/.uid
  find_uid "${ALLOW_PACKAGES}" "${ALLOW_ALL_UID}"
  printf 'ALLOW_UDP_UID=' >> ${home_path}/.uid
  find_uid "${ALLOW_UDP_PACKAGES}" "${ALLOW_UDP_UID}"

  # Saving configuration
  for var in ${CONFIG_VARS}
  do
    echo_v ${var}
  done
}

find_uid()
{
  if [ -f ${PACKAGES} ]
  then
    for PACKAGE in ${1}
    do
      uid=$(awk "/^${PACKAGE} /{print \$2}" ${PACKAGES})
      if [ -n "${uid}" ] && ! echo "${2}" | grep -qw "${uid}"
      then
        printf '%s ' "${uid}" >> ${home_path}/.uid
      fi
    done
  fi
  echo "${2} " >> ${home_path}/.uid
}

create_tun()
{
  if [ -c /dev/tun ]
  then
    [ -e /dev/net/tun ] || ( mkdir -p /dev/net \
      && ln -sf /dev/tun /dev/net/tun )
  else
    [ -c /dev/net/tun ] || ( mkdir -p /dev/net \
      && mknod /dev/net/tun c 10 200 \
      && chmod 600 /dev/net/tun )
  fi
}

find_configuration()
{
  echo $(grep -E '^[^#]' ${home_path}/.uid | \
    grep -E "^${1}=" | awk -F= '{print $2}' \
  )
}

load_configuration()
{
  # .uid 不存在时（例如被手动删除）保留脚本中的默认值，避免变量被清空
  [ -f ${home_path}/.uid ] || return 0

  # 只覆盖 .uid 中存在的键：旧版本生成的 .uid 缺少新增的键时保留脚本默认值，
  # 避免 GID 等被清空导致规则删除失败
  for var in ${CONFIG_VARS} ALLOW_ALL_UID ALLOW_UDP_UID
  do
    if grep -q "^${var}=" ${home_path}/.uid
    then
      eval "${var}=\"\$(find_configuration ${var})\""
    fi
  done
}

ip46tables()
{
  iptables -w ${WAIT_TIME} ${@}
  if [ "${ENABLE_IPv6}" = 1 ]
  then
    ip6tables -w ${WAIT_TIME} ${@}
  fi
}

ip46route()
{
  ip -4 route ${@}
  if [ "${ENABLE_IPv6}" = 1 ]
  then
    ip -6 route ${@}
  fi
}

ip46rule()
{
  ip -4 rule ${@}
  if [ "${ENABLE_IPv6}" = 1 ]
  then
    ip -6 rule ${@}
  fi
}

xray_rule()
{
  ip46rule ${1} fwmark ${MARK} table ${TABLE} pref ${PREF}
  ip46route ${1} local default dev lo table ${TABLE}

  # Accept Proxy-Core traffic
  ip46tables -t mangle -${2} XRAY_MASK \
    -m owner --gid ${GID} \
    -j RETURN

  # Accept DHCP
  ip46tables -t mangle -${2} XRAY_MASK \
    -p udp --dport 67:68 \
    -j RETURN

  # Accept traffic from specific source
  for H in ${ALLOW_IP_SOURCE}
  do
    case "${H}" in
      *:*)
        if [ "${ENABLE_IPv6}" = 1 ]
        then
          ip6tables -w ${WAIT_TIME} -t mangle -${2} XRAY \
            -s ${H} -j RETURN
        fi
        ;;
      *)
        iptables -w ${WAIT_TIME} -t mangle -${2} XRAY \
          -s ${H} -j RETURN
        ;;
    esac
  done

  # 某些规则需要用 Insert 的方式，而不能是 Append
  local FOP="D"
  if [ "${2}" = "A" ]
  then
    FOP="I"
  fi
  ip46tables -t filter -${FOP} INPUT \
    -m mark --mark ${MARK} \
    -j ACCEPT
  ip46tables -t filter -${FOP} FORWARD \
    -m mark --mark ${MARK} \
    -j ACCEPT

  # Direct proxy destination hosts
  for IP in ${ALLOW_IP_EXCEPT}
  do
    for PROTO in tcp udp
    do
      ip46tables -t mangle -${2} XRAY \
        -d ${IP} \
        -p ${PROTO} \
        -j TPROXY \
        --on-port ${4} --tproxy-mark ${MARK}
      ip46tables -t mangle -${2} XRAY_MASK \
        -d ${IP} \
        -p ${PROTO} \
        -j MARK \
        --set-mark ${MARK}
    done
  done

  [ "${ALLOW_REMOTE_UDP}" = 1 ] && \
    ip46tables -t mangle \
      -${2} XRAY \
      -p udp ! --dport 53 \
      -m mark ! --mark ${MARK} \
      -j RETURN
  [ "${ALLOW_LOCAL_UDP}" = 1 ] && \
    ip46tables -t mangle \
      -${2} XRAY_MASK \
      -p udp ! --dport 53 \
      -j RETURN
  [ "${ALLOW_REMOTE_TCP}" = 1 ] && \
    ip46tables -t mangle \
      -${2} XRAY \
      -p tcp \
      -m mark ! --mark ${MARK} \
      -j RETURN
  [ "${ALLOW_LOCAL_TCP}" = 1 ] && \
    ip46tables -t mangle \
      -${2} XRAY_MASK \
      -p tcp \
      -j RETURN

  if [ "${ALLOW_REMOTE_DNS}" = 1 ] || [ "${3}" = 'tiny' ]
  then
    ip46tables -t mangle -${2} XRAY \
      -p udp --dport 53 \
      -m mark ! --mark ${MARK} \
      -j RETURN
  fi
  if [ "${ALLOW_LOCAL_DNS}" = 1 ] || [ "${3}" = 'tiny' ]
  then
    ip46tables -t mangle -${2} XRAY_MASK \
      -p udp --dport 53 \
      -j RETURN
  else
    ip46tables -t mangle -${2} XRAY_MASK \
      -p udp --dport 53 \
      -j MARK --set-mark ${MARK}
  fi

  # Proxy DNS
  ip46tables -t mangle -${2} XRAY \
    -p udp --dport 53 \
    -j TPROXY \
    --on-port ${4} --tproxy-mark ${MARK}

  for IP in ${ALLOW_IP}
  do
    iptables -t mangle -${2} XRAY \
      -w ${WAIT_TIME} \
      -d ${IP} -j RETURN
    iptables -t mangle -${2} XRAY_MASK \
      -w ${WAIT_TIME} \
      -d ${IP} -j RETURN
  done

  if [ "${ENABLE_IPv6}" = 1 ]
  then
    for IP in ${ALLOW_IPv6}
    do
      ip6tables -t mangle -${2} XRAY \
        -d ${IP} -j RETURN
      ip6tables -t mangle -${2} XRAY_MASK \
        -d ${IP} -j RETURN
    done
  fi

  [ "${ALLOW_WLAN}" = 1 ] && \
    ip46tables -t mangle -${2} OUTPUT \
      -o wlan+ \
      -j ACCEPT

  for U in ${ALLOW_ALL_UID}
  do
    [ -z ${U} ] || \
      ip46tables -t mangle -${2} XRAY_MASK \
        -m owner --uid ${U} \
        -j RETURN
  done
  for U in ${ALLOW_UDP_UID}
  do
    [ -z ${U} ] || \
      ip46tables -t mangle -${2} XRAY_MASK \
        -p udp \
        -m owner --uid ${U} \
        -j RETURN
  done

  [ "${3}" = 'tiny' ] && \
    ip46tables -t mangle -${2} XRAY_MASK \
      -p udp \
      -j DROP

  for PROTO in tcp udp
  do
    ip46tables -t mangle -${2} XRAY \
      -p ${PROTO} \
      -j TPROXY \
      --on-port ${4} --tproxy-mark ${MARK}
    ip46tables -t mangle -${2} XRAY_MASK \
      -p ${PROTO} \
      -j MARK --set-mark ${MARK}

    ip46tables -t mangle \
      -${FOP} PREROUTING \
      -w ${WAIT_TIME} \
      -p ${PROTO} \
      -j XRAY
    ip46tables -t mangle \
      -${2} OUTPUT \
      -w ${WAIT_TIME} \
      -p ${PROTO} \
      -j XRAY_MASK
  done

  ip46tables -t mangle -${2} DIVERT \
    -p tcp \
    -j MARK --set-mark ${MARK}
  ip46tables -t mangle -${2} DIVERT \
    -p tcp \
    -j ACCEPT
  ip46tables -t mangle -${FOP} PREROUTING \
    -p tcp \
    -m socket \
    -j DIVERT || true
}

# 按进程名结束进程，兼容不同系统
# 找不到进程时返回非 0，调用处按需加 `|| true`
kill_proc()
{
  # 不用 pkill -x：旧版 busybox（如 1.30）的 pgrep/pkill 匹配的是 argv[0] 而不是进程名，
  # 进程以 ./Tools/xray 启动时 `pkill -x xray` 匹配不到
  if command -v pidof > /dev/null 2>&1
  then
    local pids
    pids="$(pidof "${1}")" || return 1
    kill ${pids}
  elif command -v killall > /dev/null 2>&1
  then
    killall "${1}"
  else
    local found=1
    for dir in /proc/[0-9]*
    do
      if [ "$(cat ${dir}/comm 2> /dev/null)" = "${1}" ]
      then
        kill "${dir##*/}" 2> /dev/null && found=0
      fi
    done
    return ${found}
  fi
}

# 尽力清理：规则/进程可能本来就不存在（例如断电重启后），
# 任何一步失败都不能中断脚本，因此每条命令都以 `|| true` 结尾。
# 以 `|| true` 方式调用 xray_rule 时，其内部的 set -e 不生效，每条删除都会被尝试。
clean_rules()
{
  xray_rule del D ${1} ${2} || true
  ip46tables -t mangle -X XRAY || true
  ip46tables -t mangle -X XRAY_MASK || true
  ip46tables -t mangle -X DIVERT || true
}

# 记录当前正在执行的启动步骤，失败时由 rollback 打印，便于排错
STEP=''
CORE_PID=''
step()
{
  STEP="${*}"
}

# 启动前检查程序是否存在，给出明确的错误
require()
{
  if [ ! -x "${1}" ]
  then
    printf '\033[91m%s: not found or not executable\033[0m\n' "${1}" >&2
    return 1
  fi
}

# 开启过程中任一命令失败时（set -e 触发退出），撤销已做的改动，保持 disabled 状态
rollback()
{
  # 必须是第一条命令：$? 为触发退出的那条命令的返回值
  local rc=${?}

  printf '\033[91mStart failed (exit code %s) at step: %s\033[0m\n' "${rc}" "${STEP}" >&2
  case "${STEP}" in
    *esocket*)
      echo "--- ${home_path}/sock.log:" >&2
      tail -n 5 ${home_path}/sock.log >&2 || true
      ;;
  esac
  echo 'Rolling back.' >&2

  clean_rules ${1} ${2} > /dev/null 2>&1
  ip -6 rule del pref ${PREF} > /dev/null 2>&1 || true
  # 按 PID 结束刚启动的内核：刚 fork 时进程名可能还不是 xray，单靠进程名会漏掉
  if [ -n "${CORE_PID}" ]
  then
    kill ${CORE_PID} > /dev/null 2>&1 || true
  fi
  kill_proc esocket > /dev/null 2>&1 || true
  kill_proc xray > /dev/null 2>&1 || true
  rm -f ${home_path}/.uid
}

core_open()
{
  require ${home_path}/run
  require ${home_path}/xray
  if [ "${XRAY_THREAD_SOCKET}" = 1 ]
  then
    require ${home_path}/esocket
  fi

  generate_uid
  load_configuration

  ulimit -n 32768

  trap "rollback xray ${TPROXY_PORT}" EXIT

  # 先建链和规则：-N 失败（链已存在，说明有残留规则）会立即退出并回滚
  step 'create iptables chains (already exist? run close first)'
  ip46tables -t mangle -N XRAY
  ip46tables -t mangle -N XRAY_MASK
  ip46tables -t mangle -N DIVERT

  step 'add ip rules / routes / iptables rules'
  xray_rule add A xray ${TPROXY_PORT}

  if [ "${ENABLE_IPv6}" = 0 ]
  then
    step 'deny IPv6: ip -6 rule add unreachable (busybox ip? install ip-full)'
    ip -6 rule add unreachable pref ${PREF} # Deny IPV6
  fi

  step 'start xray'
  ${home_path}/run ${GID} \
    ${home_path}/xray run \
    -c ${home_path}/config_xray.json \
    > ${home_path}/core.log 2>&1 &
  CORE_PID=${!}

  if [ "${XRAY_THREAD_SOCKET}" = 1 ]
  then
    step 'start esocket'
    ${home_path}/esocket \
      -p ${TCP_PORT} \
      -u ${ALLOW_UID} \
      -r ${SERVER_ADDR} \
      -d > ${home_path}/sock.log 2>&1
  fi

  # 全部成功后才记录状态
  trap - EXIT
  mv ${0%/*}/disabled ${0%/*}/enabled
  echo 'xray' > ${0%/*}/enabled

  printf '\033[92mXray Done.\033[0m\n'
}

core_close()
{
  load_configuration

  clean_rules xray ${TPROXY_PORT}

  if [ "${ENABLE_IPv6}" = 0 ]
  then
    ip -6 rule del pref ${PREF} || true # Allow IPV6
  fi

  [ "${XRAY_THREAD_SOCKET}" = 1 ] && kill_proc esocket || true
  kill_proc xray || true

  rm -f ${home_path}/.uid
  mv ${0%/*}/enabled ${0%/*}/disabled
}

tiny_open()
{
  require ${home_path}/esocket

  echo 1 > /proc/sys/net/ipv4/ip_forward
  echo 1 > /proc/sys/net/ipv4/ip_dynaddr

  generate_uid
  load_configuration

  # create_tun

  trap "rollback tiny ${TCP_PORT}" EXIT

  step 'create iptables chains (already exist? run close first)'
  ip46tables -t mangle -N XRAY
  ip46tables -t mangle -N XRAY_MASK
  ip46tables -t mangle -N DIVERT

  step 'add ip rules / routes / iptables rules'
  xray_rule add A tiny ${TCP_PORT}

  step 'deny IPv6: ip -6 rule add unreachable (busybox ip? install ip-full)'
  ip -6 rule add unreachable pref ${PREF}

  step 'start esocket'
  ${home_path}/esocket \
    -p ${TCP_PORT} \
    -u 0 \
    -r ${SERVER_ADDR} \
    -d > ${home_path}/sock.log 2>&1

  # 全部成功后才记录状态
  trap - EXIT
  mv ${0%/*}/disabled ${0%/*}/enabled
  echo 'esocket' > ${0%/*}/enabled

  printf '\033[92mTiny Done.\033[0m\n'
}

tiny_close()
{
  echo 0 > /proc/sys/net/ipv4/ip_forward
  echo 0 > /proc/sys/net/ipv4/ip_dynaddr

  load_configuration

  ip -6 rule del pref ${PREF} || true
  kill_proc esocket || true

  clean_rules tiny ${TCP_PORT}

  rm -f ${home_path}/.uid
  mv ${0%/*}/enabled ${0%/*}/disabled
}

# 按状态文件中记录的核心关闭
close()
{
  case "${1}" in
    'esocket') tiny_close ;;
    'xray')          core_close ;;
    *)
      echo "Unknown status: ${1}"
      exit 127
      ;;
  esac
}

usage()
{
  echo "Usage: ${0} <t|x|s>"
  echo '  t  启动/关闭 esocket 模式'
  echo '  x  启动/关闭 xray 模式'
  echo '  s  查看运行状态'
  exit 2
}

[ ${#} -eq 1 ] || usage

# 当前状态：enabled 文件中记录的核心名；disabled 时为空
if [ -f ${0%/*}/enabled ]
then
  status=$(cat ${0%/*}/enabled)
elif [ -f ${0%/*}/disabled ]
then
  status=''
else
  echo "Undefined error: neither enabled nor disabled exists."
  exit 1
fi

# "<当前状态>:<参数>"
#   相同核心再次执行 → 关闭；其他核心在运行 → 先关闭再切换；未运行 → 直接启动
case "${status}:${1}" in
  *:s)
    [ -n "${status}" ] \
      && echo "MLKit is running. (${status})" \
      || echo 'MLKit is stopped.'
    ;;
  esocket:t | xray:x)
    close "${status}"
    ;;
  :t)
    tiny_open
    ;;
  :x)
    core_open
    ;;
  *:t)
    close "${status}"
    tiny_open
    ;;
  *:x)
    close "${status}"
    core_open
    ;;
  *)
    usage
    ;;
esac
