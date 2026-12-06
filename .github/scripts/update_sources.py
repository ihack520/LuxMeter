#!/usr/bin/env python3
"""自动更新 SideStore / AltStore 兼容的 sources.json 订阅源。"""

import json
import os
import sys
from datetime import datetime, timezone
from pathlib import Path


def main() -> None:
    repo = os.environ["GITHUB_REPOSITORY"]
    branch = os.environ.get("DEFAULT_BRANCH", "main")
    version = os.environ["APP_VERSION"]
    build_version = os.environ["BUILD_NUMBER"]
    tag = os.environ["RELEASE_TAG"]
    ipa_size = int(os.environ["IPA_SIZE"])
    ipa_sha256 = os.environ["IPA_SHA256"]
    release_notes = os.environ.get("RELEASE_NOTES", f"v{version} 自动构建发布")

    owner = repo.split("/")[0]
    raw_base = f"https://raw.githubusercontent.com/{repo}/{branch}"
    source_url = f"{raw_base}/sources.json"
    icon_url = f"{raw_base}/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
    download_url = f"https://github.com/{repo}/releases/download/{tag}/LuxMeter-unsigned.ipa"
    now_iso = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

    sources_path = Path("sources.json")
    if sources_path.exists():
        data = json.loads(sources_path.read_text(encoding="utf-8"))
    else:
        data = {}

    data["name"] = "Lux Meter 测光表源"
    data["identifier"] = "com.luxmeter.source"
    data["sourceURL"] = source_url
    data.setdefault("news", [])

    apps = data.setdefault("apps", [])
    app = next((item for item in apps if item.get("bundleIdentifier") == "com.luxmeter.app"), None)
    if app is None:
        app = {
            "name": "LuxMeter",
            "bundleIdentifier": "com.luxmeter.app",
            "developerName": owner,
            "subtitle": "实时环境光度（Lux）测量与实体仪多点校准",
            "localizedDescription": "基于 iPhone 摄像头物理曝光参数实时计算环境光照度（Lux），支持前/后摄切换、数值锁定与实体光度仪多点对数校准。",
            "iconURL": icon_url,
            "tintColor": "2E64E5",
            "versions": [],
            "appPermissions": {
                "entitlements": [],
                "privacy": {
                    "NSCameraUsageDescription": "需要使用摄像头采集实时曝光参数以计算环境光照度（Lux），不会拍摄或保存任何图像。"
                },
            },
        }
        apps.append(app)
    else:
        app["name"] = "LuxMeter"
        app["developerName"] = owner
        app["iconURL"] = icon_url

    new_entry = {
        "version": version,
        "buildVersion": build_version,
        "date": now_iso,
        "localizedDescription": release_notes,
        "downloadURL": download_url,
        "size": ipa_size,
        "sha256": ipa_sha256,
        "minOSVersion": "17.0",
    }

    versions = [
        v for v in app.get("versions", [])
        if not (v.get("version") == version and v.get("buildVersion") == build_version)
    ]
    versions.insert(0, new_entry)
    app["versions"] = versions[:10]

    # 同步顶层兼容字段（部分旧版客户端会读取）
    app["version"] = version
    app["versionDate"] = now_iso
    app["downloadURL"] = download_url
    app["size"] = ipa_size

    sources_path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Updated sources.json for v{version} (build {build_version})")


if __name__ == "__main__":
    try:
        main()
    except KeyError as exc:
        print(f"Missing required environment variable: {exc}", file=sys.stderr)
        sys.exit(1)
