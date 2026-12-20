# Otakiage — Blender素材のMetalアニメーション

素材: `/Users/honoka/Downloads/Otakiage/fire.blend`

## 現在の描画

元シーンのMantaflowを解像度128で再ベイクし、タイムライン1〜250を24fpsで反復再生する。BakedFire.binは各フレームのflame、density、temperatureを8ビットに量子化した圧縮ボリューム。BakedFire.jsonには各フレームの寸法、圧縮範囲、Blenderの評価済みドメインから取得したワールド境界が入る。

tools/export_blender_fire.py は薪の各メッシュにワールド変換を適用し、炎と共通の (x,z,-y) 変換で出力する。Metalは薪の深度までボリュームの発光と吸収を積分する。カメラ・照明・ノイズ・トーンマッピングはアプリ用で、燃焼操作は薪の照明に反映する。

## 旧方式と素材の由来

Blenderの薪モデルと流体シミュレーションを48枚の透過PNGに焼き込み、8列×6行のFireAtlas.pngとしてアプリに同梱する。MetalKitのMTKViewとFireShaders.metalでフレーム補間とループ境界のクロスフェードを描画する。Blenderの3D流体ソルバーをiPhoneで実行する構成ではない。

- 解像度: 1フレーム320×384、アトラス2560×2304。
- シミュレーション: 元ファイルの設定を使用、アプリ表示向けに解像度48で再ベイク。
- 炎のキャッシュ先は存在したが、データは空だったため再計算。
- Blender 5.3で元のボリュームマテリアルの表示が崩れたため、書き出し時は元のflameグリッドを発光に接続したマテリアルへ差し替え。薪のモデルとテクスチャ、炎のシミュレーション設定は元素材由来。照明とカメラはモバイル表示向けに追加。
- 元の60〜107フレームを24fpsで再生。先頭8フレームを末尾へ重ね、約1.67秒の連続ループにする。
- Metal描画は30fps。燃焼状態は既存のFireEnvelopeに従い大きさ・明るさに反映。
- バックグラウンド・入力中は描画を停止。炎の再生はReduce Motion設定では停止しない。お焚き上げ画面を開いている間は背面のホーム画面の炎も停止。
- Metalや素材を読み込めない場合は既存のFireSmall画像へフォールバックし、OSLogに記録。
- 写真削除・言葉の消去・炎との接触判定・音声処理は変更しない。

## 再生成

`tools/bake_fire.py`を指定素材に対してBlenderバックグラウンドモード（`--disable-autoexec`）で実行。
生成した`baked-fire.blend`に対し`tools/render_fire.py`を実行する。EEVEEを使用する場合は`FIRE_RENDER_ENGINE=BLENDER_EEVEE`を指定。
`tools/make_atlas.swift`をコンパイルして、入力フレームフォルダと出力PNGパスを引数に実行する。


## 旧方式の検証結果

- 元のデスクトップXcodeプロジェクトをiOS Simulator向けarm64でビルド成功（Xcode 27.2、署名なし）。
- Metalの実GPU描画で通常時・燃焼時・ループ境界を確認。
- ループ前後の画像の平均差は0.0078/255以下。通常時と燃焼時の平均差は4.16/255で、表示の変化を確認。
- Xcode最適化後のアプリ内FireAtlas.pngでもMetal描画を確認。
- 元のFireView.swiftとContentView.swiftは作業フォルダのoriginal/に保存。
