# vrchat-profile-switcher

## 背景

VRChatのゲーム内設定は、ほぼ全てがレジストリの `HKCU\Software\VRChat\vrchat` に保存されている。`config.json` が受け持つのはキャッシュ設定など一部だけで、グラフィックスやパーオーディオ設定等のゲーム内設定は含まれない。

起動オプション `--profile=N` で分離されるのはログイン情報だけで、アカウントを切り替えてもゲーム内設定はWindowsユーザー単位で共有され続けます。

このスクリプトはレジストリキー全体を `.reg` ファイルとしてプロファイル単位でエクスポート/インポートすることで解決します。

## 仕組み

実機で挙動を確認した範囲では、VRChatのレジストリの扱いは次の通り

- 書き込みは動的。VRChat実行中に設定を変えると、即座にレジストリへ反映される。
- 読み込みは起動時の1回だけ。起動後に外部からレジストリを書き換えても、そのVRChatには反映されない。ワールド移動でも再読み込みされない。

この性質のおかげで、Apply(レジストリの入れ替え)は起動中のVRChatに影響せず、Saveはいつ実行しても現在の実際の値を保存できる。2窓目を起動する直前に2窓目用のプロファイルをApplyすれば、ウィンドウごとに別の設定で同時起動できます。

## 使い方

Windows PowerShell 5.1以降で動きます。管理者権限は不要です(HKCUしか触らないため)

```powershell
# VRChat起動前にプロファイルを反映
.\main.ps1 -Name main -Action Apply

# (いつも通りVRChatを起動してプレイ)

# 現在の設定をプロファイルへ保存(プレイ中でも終了後でもよい)
.\main.ps1 -Name main -Action Save
```

2窓で別設定にする場合:

```powershell
.\main.ps1 -Name main -Action Apply
# 1窓目を起動(--profile=0 など)

.\main.ps1 -Name sub -Action Apply
# Apply完了後、すぐに2窓目を起動(--profile=1 など)
# Applyが終わるまで1窓目側の設定はいじらないこと
```

`-Force` を付けると確認プロンプトを省略します。

## 起動まで行う

`-Launch` を付けると、Apply完了後にそのままVRChatを起動します。

```powershell
.\main.ps1 -Name main -Action Apply -Launch
.\main.ps1 -Name sub  -Action Apply -Launch
```

`-LaunchArgs` で実行引数を追加できます(下記configの引数の後ろに連結されます)。

```powershell
.\main.ps1 -Name sub -Action Apply -Launch -LaunchArgs '--no-vr'
```

launch.exeのパスとプロファイル別の起動引数は `%LocalAppData%\VRChatProfileSwitcher\config.json` で指定できます。
初回実行時に標準のSteamインストール先を設定したテンプレートが自動生成され、Apply/Saveしたプロファイルのエントリは空の `args` で自動追記されます(既存のエントリは変更されません)。

```json
{
  "launchExe": "C:\\Program Files (x86)\\Steam\\steamapps\\common\\VRChat\\launch.exe",
  "profiles": {
    "main": { "args": ["--profile=0"] },
    "sub": { "args": ["--profile=1", "--no-vr"] }
  }
}
```

## 保存先とバックアップ

- プロファイル本体: `%LocalAppData%\VRChatProfileSwitcher\<名前>\` に `vrchat.reg`
- バックアップ: 同じ場所の `backup\`。Applyのたびに直前の状態を保存し、直近10世代だけ残して古いものは自動削除される

壊れたときは `backup` 内の該当タイムスタンプの `.reg` を `reg import` すれば戻せます。

## 注意点

- Applyは `reg delete` でキーを丸ごと消してから入れ直す。インポートに失敗した場合は直前のバックアップから自動復元されます。
- Apply実行中に、起動中の別のVRChat側で設定を変更しないこと。書き込みが競合して値が失われるおそれがあります。
- 複数窓の起動中は全てが同じレジストリキーへ書き込むため、その状態でSaveすると各窓の変更が混ざったスナップショットになります。一度VRCを再起動して片方は弄らずに設定を詰めた後にSaveするのが確実です。
