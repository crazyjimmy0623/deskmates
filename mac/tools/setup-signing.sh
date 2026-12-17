#!/bin/bash
# 做一張只給這台 Mac 用的簽名憑證「Deskmates Local」，放進登入鑰匙圈並設成可以簽程式。只要跑一次。
# 有了它每次重編簽名都一樣，系統給過的「輔助使用」權限不會失效（Deskmates 靠它讀動態島的大小）。
# 中間會跳出視窗要你的登入密碼（設定信任）。
# 不要了：鑰匙圈存取 → 登入 → 我的憑證，刪掉「Deskmates Local」
set -e
ID="Deskmates Local"
has_id() { security find-identity -v -p codesigning | grep -q "\"$ID\""; }

if has_id; then
    echo "已經有「${ID}」了"
    exit 0
fi
# 以前做的叫「KnightNotch Local」「BunbunNotch Local」：有就照用（build.sh 都認），不用再做一張
for OLD in "KnightNotch Local" "BunbunNotch Local"; do
    if security find-identity -v -p codesigning | grep -q "\"$OLD\""; then
        echo "已經有以前做的「${OLD}」，build.sh 會照用"
        exit 0
    fi
done
if security find-certificate -c "$ID" >/dev/null 2>&1; then
    echo "鑰匙圈裡已經有一張「${ID}」但還不能簽程式。打開「鑰匙圈存取」找它 → 取得資訊 → 信任 → 程式碼簽署選「永遠信任」，或刪掉再跑一次" >&2
    exit 1
fi

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cat > "$T/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $ID
[ext]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:false
CNF
openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$T/cert.cnf" \
    -keyout "$T/key.pem" -out "$T/cert.pem"
openssl pkcs12 -export -inkey "$T/key.pem" -in "$T/cert.pem" -out "$T/id.p12" -passout pass:x \
    -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES -macalg sha1
security import "$T/id.p12" -k ~/Library/Keychains/login.keychain-db -P x -T /usr/bin/codesign
security add-trusted-cert -r trustRoot -p codeSign -k ~/Library/Keychains/login.keychain-db "$T/cert.pem"

if has_id; then
    echo "好了。接著 ./build.sh，打開 Deskmates，在「系統設定 → 隱私權與安全性 → 輔助使用」把 Deskmates 打開（只要一次）"
else
    echo "憑證放進去了，但系統還不認它能簽程式。打開「鑰匙圈存取」找「${ID}」→ 取得資訊 → 信任 → 程式碼簽署選「永遠信任」" >&2
    exit 1
fi
