#!/usr/bin/env bash
# ms.sh - 微软账号设备码登录、令牌刷新与启动凭据准备。
#
# 流程: Microsoft OAuth 设备码 -> Xbox Live -> XSTS -> Minecraft Services -> Profile
# 令牌保存在 $MS_ACCOUNT_FILE（权限 600），不写入日志。
# 需要用户在设置中配置自己在 Microsoft Entra ID 注册的公共客户端 ID。

MS_DEVICE_CODE_URL="https://login.microsoftonline.com/consumers/oauth2/v2.0/devicecode"
MS_TOKEN_URL="https://login.microsoftonline.com/consumers/oauth2/v2.0/token"
MS_SCOPE="XboxLive.signin offline_access"
MS_XBL_URL="https://user.auth.xboxlive.com/user/authenticate"
MS_XSTS_URL="https://xsts.auth.xboxlive.com/xsts/authorize"
MS_MC_LOGIN_URL="https://api.minecraftservices.com/authentication/login_with_xbox"
MS_MC_PROFILE_URL="https://api.minecraftservices.com/minecraft/profile"

MS_DEVICE_CODE=""
MS_USER_CODE=""
MS_VERIFICATION_URI=""
MS_INTERVAL=5
MS_EXPIRES_IN=900

MS_ACC_CLIENT_ID=""
MS_ACC_REFRESH_TOKEN=""
MS_ACC_MC_ACCESS_TOKEN=""
MS_ACC_MC_EXPIRES_AT=0
MS_ACC_UUID=""
MS_ACC_NAME=""
MS_ACC_XUID=""

# 启动时使用的账号字段（离线账号或微软账号）
ACCOUNT_NAME=""
ACCOUNT_UUID=""
ACCOUNT_ACCESS_TOKEN="0"
ACCOUNT_USER_TYPE="legacy"
ACCOUNT_XUID=""
ACCOUNT_CLIENT_ID="0"

ms_client_id() {
    printf '%s' "${CFG_MS_CLIENT_ID:-}"
}

_ms_json_escape() {
    local s=${1:-}
    s=${s//\\/\\\\}
    s=${s//\"/\\\"}
    s=${s//$'\n'/\\n}
    s=${s//$'\r'/\\r}
    s=${s//$'\t'/\\t}
    printf '%s' "$s"
}

_ms_reset_account_vars() {
    MS_ACC_CLIENT_ID=""
    MS_ACC_REFRESH_TOKEN=""
    MS_ACC_MC_ACCESS_TOKEN=""
    MS_ACC_MC_EXPIRES_AT=0
    MS_ACC_UUID=""
    MS_ACC_NAME=""
    MS_ACC_XUID=""
}

# 读取账号文件到 MS_ACC_*。文件不存在返回 1。
ms_account_load() {
    local key value
    _ms_reset_account_vars
    [[ -f $MS_ACCOUNT_FILE ]] || return 1
    while IFS='=' read -r key value || [[ -n ${key:-} ]]; do
        value=${value%$'\r'}
        case $key in
            client_id)       MS_ACC_CLIENT_ID=$value ;;
            refresh_token)   MS_ACC_REFRESH_TOKEN=$value ;;
            mc_access_token) MS_ACC_MC_ACCESS_TOKEN=$value ;;
            mc_expires_at)   MS_ACC_MC_EXPIRES_AT=$value ;;
            uuid)            MS_ACC_UUID=$value ;;
            name)            MS_ACC_NAME=$value ;;
            xuid)            MS_ACC_XUID=$value ;;
        esac
    done <"$MS_ACCOUNT_FILE"
    return 0
}

ms_account_save() {
    local tmp
    mkdir -p "$ACCOUNT_DIR" || return 1
    chmod 700 "$ACCOUNT_DIR" 2>/dev/null || true
    tmp="$MS_ACCOUNT_FILE.tmp.$$"
    (
        umask 077
        {
            printf 'client_id=%s\n' "$MS_ACC_CLIENT_ID"
            printf 'refresh_token=%s\n' "$MS_ACC_REFRESH_TOKEN"
            printf 'mc_access_token=%s\n' "$MS_ACC_MC_ACCESS_TOKEN"
            printf 'mc_expires_at=%s\n' "$MS_ACC_MC_EXPIRES_AT"
            printf 'uuid=%s\n' "$MS_ACC_UUID"
            printf 'name=%s\n' "$MS_ACC_NAME"
            printf 'xuid=%s\n' "$MS_ACC_XUID"
        } >"$tmp"
    ) || {
        rm -f -- "$tmp"
        return 1
    }
    chmod 600 "$tmp" 2>/dev/null || true
    mv -f -- "$tmp" "$MS_ACCOUNT_FILE" || {
        rm -f -- "$tmp"
        return 1
    }
    return 0
}

ms_account_clear() {
    rm -f -- "$MS_ACCOUNT_FILE"
    _ms_reset_account_vars
}

# 主界面显示的账号名称，例如 “Alex（微软）” 或 “Steve（离线）”。
ms_account_display_name() {
    if [[ ${CFG_ACCOUNT_TYPE:-offline} == microsoft ]]; then
        if ms_account_load && [[ -n $MS_ACC_NAME ]]; then
            printf '%s（微软）' "$MS_ACC_NAME"
        else
            printf '微软账号（需重新登录）'
        fi
    else
        printf '%s（离线）' "$CFG_USERNAME"
    fi
}

# 是否有一个可用的微软账号档案（不检查令牌是否过期）。
ms_account_valid() {
    [[ ${CFG_ACCOUNT_TYPE:-offline} == microsoft ]] || return 1
    ms_account_load || return 1
    [[ -n $MS_ACC_NAME && -n $MS_ACC_UUID && -n $MS_ACC_MC_ACCESS_TOKEN ]]
}

# 请求设备码。成功后 MS_DEVICE_CODE/MS_USER_CODE/... 可用。
ms_request_device_code() {
    local client_id=${1:-$(ms_client_id)}
    local tmpdir out code err desc

    if ! valid_uuid "$client_id"; then
        log "微软客户端 ID 未配置或格式无效（需要 Azure 应用的 UUID）"
        return 1
    fi
    tmpdir="$CACHE_DIR/.ms-device.$$.$RANDOM"
    mkdir -p "$tmpdir" 2>/dev/null || return 1
    chmod 700 "$tmpdir" 2>/dev/null || true
    out="$tmpdir/device.json"

    if ! code=$(http_post_form "$MS_DEVICE_CODE_URL" "$out" \
        client_id "$client_id" scope "$MS_SCOPE"); then
        log "无法连接 Microsoft 登录服务"
        rm -rf -- "$tmpdir"
        return 1
    fi
    if [[ $code != 200 ]]; then
        err=""
        desc=""
        if json_load "$out" 2>/dev/null; then
            err=$(json_get /error || true)
            desc=$(json_get /error_description || true)
        fi
        log "请求设备码失败 (HTTP $code): ${err:-unknown} ${desc}"
        rm -rf -- "$tmpdir"
        return 1
    fi
    if ! json_load "$out"; then
        rm -rf -- "$tmpdir"
        return 1
    fi
    MS_DEVICE_CODE=$(json_get /device_code || true)
    MS_USER_CODE=$(json_get /user_code || true)
    MS_VERIFICATION_URI=$(json_get /verification_uri || true)
    MS_INTERVAL=$(json_get /interval || true)
    MS_EXPIRES_IN=$(json_get /expires_in || true)
    [[ $MS_INTERVAL =~ ^[0-9]+$ ]] || MS_INTERVAL=5
    [[ $MS_EXPIRES_IN =~ ^[0-9]+$ ]] || MS_EXPIRES_IN=900
    (( MS_INTERVAL < 1 )) && MS_INTERVAL=5
    rm -rf -- "$tmpdir"

    if [[ -z $MS_DEVICE_CODE || -z $MS_USER_CODE || -z $MS_VERIFICATION_URI ]]; then
        log "Microsoft 设备码响应缺少必要字段"
        return 1
    fi
    return 0
}

# 使用设备码得到的 Microsoft 令牌完成 Xbox Live -> XSTS -> Minecraft 登录，并保存账号。
ms_exchange_and_save() {
    local client_id=$1 ms_access=$2 refresh_token=$3
    local tmpdir code xbl_token xbl_uhs xsts_token xsts_uhs xsts_xid
    local mc_token mc_expires profile_id profile_name xerr
    local msg

    tmpdir="$CACHE_DIR/.ms-exchange.$$.$RANDOM"
    mkdir -p "$tmpdir" 2>/dev/null || return 1
    chmod 700 "$tmpdir" 2>/dev/null || true

    # 1. Xbox Live 用户认证
    ( umask 077
      printf '{"Properties":{"AuthMethod":"RPS","SiteName":"user.auth.xboxlive.com","RpsTicket":"d=%s"},"RelyingParty":"http://auth.xboxlive.com","TokenType":"JWT"}' \
          "$(_ms_json_escape "$ms_access")" >"$tmpdir/xbl.json"
    ) || {
        rm -rf -- "$tmpdir"
        return 1
    }
    if ! code=$(http_post_json "$MS_XBL_URL" "$tmpdir/xbl.json" "$tmpdir/xbl.out"); then
        log "Xbox Live 认证请求失败（网络错误）"
        rm -rf -- "$tmpdir"
        return 1
    fi
    if [[ $code != 200 ]]; then
        log "Xbox Live 认证失败 (HTTP $code)"
        rm -rf -- "$tmpdir"
        return 1
    fi
    json_load "$tmpdir/xbl.out" || {
        rm -rf -- "$tmpdir"
        return 1
    }
    xbl_token=$(json_get /Token || true)
    xbl_uhs=$(json_get /DisplayClaims/xui/0/uhs || true)
    if [[ -z $xbl_token || -z $xbl_uhs ]]; then
        log "Xbox Live 响应缺少 Token/uhs"
        rm -rf -- "$tmpdir"
        return 1
    fi

    # 2. XSTS 授权（Minecraft 依赖方）
    ( umask 077
      printf '{"Properties":{"SandboxId":"RETAIL","UserTokens":["%s"]},"RelyingParty":"rp://api.minecraftservices.com/","TokenType":"JWT"}' \
          "$(_ms_json_escape "$xbl_token")" >"$tmpdir/xsts.json"
    ) || {
        rm -rf -- "$tmpdir"
        return 1
    }
    if ! code=$(http_post_json "$MS_XSTS_URL" "$tmpdir/xsts.json" "$tmpdir/xsts.out"); then
        log "XSTS 授权请求失败（网络错误）"
        rm -rf -- "$tmpdir"
        return 1
    fi
    if [[ $code != 200 ]]; then
        xerr=""
        msg=""
        if json_load "$tmpdir/xsts.out" 2>/dev/null; then
            xerr=$(json_get /XErr || true)
            msg=$(json_get /Message || true)
        fi
        case $xerr in
            2148916233) log "该微软账号没有 Xbox Live 档案，请先在 xbox.com 创建档案" ;;
            2148916235) log "Xbox Live 在当前账号所在国家/地区不可用" ;;
            2148916236|2148916237) log "该微软账号需要完成成人验证" ;;
            2148916238) log "未成年微软账号需要加入 Microsoft 家庭组后才能登录" ;;
            *) log "XSTS 授权失败 (HTTP $code, XErr=${xerr:-unknown}): ${msg:-无详情}" ;;
        esac
        rm -rf -- "$tmpdir"
        return 1
    fi
    json_load "$tmpdir/xsts.out" || {
        rm -rf -- "$tmpdir"
        return 1
    }
    xsts_token=$(json_get /Token || true)
    xsts_uhs=$(json_get /DisplayClaims/xui/0/uhs || true)
    xsts_xid=$(json_get /DisplayClaims/xui/0/xid || true)
    if [[ -z $xsts_token || -z $xsts_uhs ]]; then
        log "XSTS 响应缺少 Token/uhs"
        rm -rf -- "$tmpdir"
        return 1
    fi

    # 3. Minecraft Services 登录
    ( umask 077
      printf '{"identityToken":"XBL3.0 x=%s;%s"}' \
          "$(_ms_json_escape "$xsts_uhs")" "$(_ms_json_escape "$xsts_token")" >"$tmpdir/mc.json"
    ) || {
        rm -rf -- "$tmpdir"
        return 1
    }
    if ! code=$(http_post_json "$MS_MC_LOGIN_URL" "$tmpdir/mc.json" "$tmpdir/mc.out"); then
        log "Minecraft Services 登录请求失败（网络错误）"
        rm -rf -- "$tmpdir"
        return 1
    fi
    if [[ $code != 200 ]]; then
        if [[ $code == 403 ]]; then
            log "Minecraft Services 登录被拒绝 (HTTP 403)：客户端 ID 可能尚未通过 Mojang 的应用审核（Invalid app registration）。请使用已获批准的客户端 ID，或到 https://aka.ms/mce-reviewappid 提交审核。"
        else
            log "Minecraft Services 登录失败 (HTTP $code)。该账号可能没有 Minecraft Java 版授权，或客户端 ID 无效。"
        fi
        rm -rf -- "$tmpdir"
        return 1
    fi
    json_load "$tmpdir/mc.out" || {
        rm -rf -- "$tmpdir"
        return 1
    }
    mc_token=$(json_get /access_token || true)
    mc_expires=$(json_get /expires_in || true)
    [[ $mc_expires =~ ^[0-9]+$ ]] || mc_expires=86400
    if [[ -z $mc_token ]]; then
        log "Minecraft Services 响应缺少 access_token"
        rm -rf -- "$tmpdir"
        return 1
    fi

    # 4. 获取正版档案
    if ! code=$(http_get_auth_json "$MS_MC_PROFILE_URL" "$mc_token" "$tmpdir/profile.out"); then
        log "获取 Minecraft 档案失败（网络错误）"
        rm -rf -- "$tmpdir"
        return 1
    fi
    if [[ $code == 404 ]]; then
        log "该微软账号没有 Minecraft Java 版档案（未购买游戏或尚未创建档案）"
        rm -rf -- "$tmpdir"
        return 1
    fi
    if [[ $code != 200 ]]; then
        log "获取 Minecraft 档案失败 (HTTP $code)"
        rm -rf -- "$tmpdir"
        return 1
    fi
    json_load "$tmpdir/profile.out" || {
        rm -rf -- "$tmpdir"
        return 1
    }
    profile_id=$(json_get /id || true)
    profile_name=$(json_get /name || true)
    if [[ ! $profile_id =~ ^[0-9a-fA-F]{32}$ || -z $profile_name ]]; then
        log "Minecraft 档案响应异常（id/name 无效）"
        rm -rf -- "$tmpdir"
        return 1
    fi

    MS_ACC_CLIENT_ID=$client_id
    MS_ACC_REFRESH_TOKEN=$refresh_token
    MS_ACC_MC_ACCESS_TOKEN=$mc_token
    MS_ACC_MC_EXPIRES_AT=$(( $(date +%s) + mc_expires ))
    MS_ACC_UUID=$profile_id
    MS_ACC_NAME=$profile_name
    MS_ACC_XUID=$xsts_xid
    if ! ms_account_save; then
        log "无法保存微软账号信息到 $MS_ACCOUNT_FILE"
        rm -rf -- "$tmpdir"
        return 1
    fi
    rm -rf -- "$tmpdir"
    log "微软账号登录成功: $profile_name"
    return 0
}

# 供 run_task 调用的设备码轮询任务。
# task_ms_login_poll <client_id> <device_code> <interval> <expires_in>
task_ms_login_poll() {
    local client_id=$1 device_code=$2 interval=${3:-5} expires=${4:-900}
    local start now out code err desc access_token refresh_token pct
    local tmpdir

    [[ $interval =~ ^[0-9]+$ ]] || interval=5
    (( interval < 1 )) && interval=5
    [[ $expires =~ ^[0-9]+$ ]] || expires=900
    start=$(date +%s)
    tmpdir="$CACHE_DIR/.ms-token.$$.$RANDOM"
    mkdir -p "$tmpdir" 2>/dev/null || return 1
    chmod 700 "$tmpdir" 2>/dev/null || true
    out="$tmpdir/token.json"

    while :; do
        now=$(date +%s)
        if (( now - start >= expires )); then
            log "微软设备码已过期，请重新开始登录"
            rm -rf -- "$tmpdir"
            return 1
        fi
        pct=$(( 5 + (now - start) * 70 / expires ))
        (( pct > 80 )) && pct=80
        progress "$pct" "等待在浏览器中完成微软登录（代码有效期剩余 $(( expires - (now - start) )) 秒）..."

        if ! code=$(http_post_form "$MS_TOKEN_URL" "$out" \
            grant_type "urn:ietf:params:oauth:grant-type:device_code" \
            client_id "$client_id" device_code "$device_code"); then
            sleep "$interval"
            continue
        fi
        if json_load "$out" 2>/dev/null; then
            err=$(json_get /error || true)
            desc=$(json_get /error_description || true)
        else
            err="invalid_response"
            desc=""
        fi
        if [[ -z $err || $err == authorization_pending ]]; then
            access_token=$(json_get /access_token || true)
            refresh_token=$(json_get /refresh_token || true)
            if [[ -n $access_token ]]; then
                progress 85 "微软授权成功，正在获取 Minecraft 账号..."
                if ! ms_exchange_and_save "$client_id" "$access_token" "$refresh_token"; then
                    rm -rf -- "$tmpdir"
                    return 1
                fi
                rm -rf -- "$tmpdir"
                progress 100 "微软账号登录成功"
                return 0
            fi
        fi
        case $err in
            authorization_pending)
                ;;
            slow_down)
                interval=$(( interval + 5 ))
                ;;
            expired_token)
                log "微软设备码已过期，请重新开始登录"
                rm -rf -- "$tmpdir"
                return 1
                ;;
            authorization_declined)
                log "微软登录被拒绝"
                rm -rf -- "$tmpdir"
                return 1
                ;;
            bad_verification_code|invalid_grant)
                log "微软登录失败: ${desc:-${err}}"
                rm -rf -- "$tmpdir"
                return 1
                ;;
            *)
                log "微软登录失败 (HTTP $code): ${err:-unknown} ${desc}"
                rm -rf -- "$tmpdir"
                return 1
                ;;
        esac
        sleep "$interval"
    done
}

# 用 refresh_token 刷新 Microsoft 令牌，并重新走 Xbox/Minecraft 登录链。
ms_refresh_tokens() {
    local client_id refresh_token new_access new_refresh tmpdir out code err desc

    ms_account_load || {
        log "本地没有微软账号信息，请重新登录微软账号"
        return 1
    }
    client_id=$MS_ACC_CLIENT_ID
    refresh_token=$MS_ACC_REFRESH_TOKEN
    if ! valid_uuid "$client_id" || [[ -z $refresh_token ]]; then
        log "微软账号的刷新令牌或客户端 ID 无效，请重新登录微软账号"
        return 1
    fi

    tmpdir="$CACHE_DIR/.ms-refresh.$$.$RANDOM"
    mkdir -p "$tmpdir" 2>/dev/null || return 1
    chmod 700 "$tmpdir" 2>/dev/null || true
    out="$tmpdir/token.json"
    if ! code=$(http_post_form "$MS_TOKEN_URL" "$out" \
        grant_type refresh_token client_id "$client_id" refresh_token "$refresh_token" scope "$MS_SCOPE"); then
        log "刷新微软令牌失败（网络错误）"
        rm -rf -- "$tmpdir"
        return 1
    fi
    if ! json_load "$out" 2>/dev/null; then
        log "刷新微软令牌失败 (HTTP $code)"
        rm -rf -- "$tmpdir"
        return 1
    fi
    err=$(json_get /error || true)
    desc=$(json_get /error_description || true)
    if [[ -n $err ]]; then
        if [[ $err == invalid_grant ]]; then
            log "微软登录已过期或被撤销，请重新登录微软账号"
        else
            log "刷新微软令牌失败 (HTTP $code): $err ${desc}"
        fi
        rm -rf -- "$tmpdir"
        return 1
    fi
    new_access=$(json_get /access_token || true)
    new_refresh=$(json_get /refresh_token || true)
    [[ -n $new_refresh ]] || new_refresh=$refresh_token
    if [[ -z $new_access ]]; then
        log "刷新微软令牌响应缺少 access_token"
        rm -rf -- "$tmpdir"
        return 1
    fi
    rm -rf -- "$tmpdir"
    ms_exchange_and_save "$client_id" "$new_access" "$new_refresh"
}

# 为启动准备账号凭据：离线账号生成离线 UUID；微软账号按需刷新令牌。
account_prepare_for_launch() {
    local now

    if [[ ${CFG_ACCOUNT_TYPE:-offline} != microsoft ]]; then
        ACCOUNT_NAME=$CFG_USERNAME
        ACCOUNT_UUID=$(offline_uuid "$CFG_USERNAME") || return 1
        ACCOUNT_ACCESS_TOKEN=0
        ACCOUNT_USER_TYPE=legacy
        ACCOUNT_XUID=""
        ACCOUNT_CLIENT_ID=0
        return 0
    fi

    if ! ms_account_load; then
        log "已选择微软账号，但本地没有登录信息，请在主界面重新登录微软账号"
        return 1
    fi
    if [[ -z $MS_ACC_NAME || -z $MS_ACC_UUID ]]; then
        log "微软账号信息不完整，请在主界面重新登录微软账号"
        return 1
    fi
    now=$(date +%s)
    if [[ -z $MS_ACC_MC_ACCESS_TOKEN || ! $MS_ACC_MC_EXPIRES_AT =~ ^[0-9]+$ ]] ||
       (( MS_ACC_MC_EXPIRES_AT - now < 300 )); then
        log "Minecraft 访问令牌即将过期，正在刷新微软账号..."
        if ! ms_refresh_tokens; then
            return 1
        fi
    fi

    ACCOUNT_NAME=$MS_ACC_NAME
    ACCOUNT_UUID=$MS_ACC_UUID
    ACCOUNT_ACCESS_TOKEN=$MS_ACC_MC_ACCESS_TOKEN
    ACCOUNT_USER_TYPE=msa
    ACCOUNT_XUID=$MS_ACC_XUID
    ACCOUNT_CLIENT_ID=$MS_ACC_CLIENT_ID
    return 0
}
