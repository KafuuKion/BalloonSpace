# key: (en, ja)
T = {
"CSV 第 %d 行无效：须为有限数字，λ ≥ 1 且递增，张力不得下降。原文件未改变。":
 ("CSV line %d is invalid: values must be finite numbers, λ ≥ 1 and increasing, and tension must not decrease. The original file is unchanged.",
  "CSVの %d 行目が無効です。値は有限の数値で、λ ≥ 1 かつ増加し、張力が減少してはいけません。元のファイルは変更されていません。"),
"CSV 第 %d 行的 ΔP 与 2T × 倍率 / (λr₀) 相差 %.3g（允许 %.0e）。未导入。":
 ("In CSV line %d, ΔP differs from 2T × scale / (λr₀) by %.3g (allowed: %.0e). Nothing was imported.",
  "CSVの %d 行目で、ΔP と 2T × 倍率 / (λr₀) の差が %.3g です（許容値：%.0e）。読み込まれていません。"),
"CSV 首行须含 lambda 与 dP_Pa 列（可选 T_N_per_m）。原文件未改变。":
 ("The first CSV row must contain the columns lambda and dP_Pa (T_N_per_m is optional). The original file is unchanged.",
  "CSVの1行目には lambda 列と dP_Pa 列が必要です（T_N_per_m 列は任意）。元のファイルは変更されていません。"),
"CSV：逐行保留 %d 个节点，未重采样或平滑。":
 ("CSV: kept all %d knots row by row, without resampling or smoothing.",
  "CSV：%d 個のノードを行ごとにそのまま保持しました。再サンプリングや平滑化は行っていません。"),
"SVG为空或超过8 MiB。原文件和草稿已保留。":
 ("The SVG is empty or larger than 8 MiB. The original file and draft are kept.",
  "SVGが空か、8 MiB を超えています。元のファイルと下書きは残っています。"),
"T 取自文件。由各行得出 r₀/倍率 = %.9g m；采用 r₀ = %.9g m、倍率 %.9g。ΔP 与 2T × 倍率 / (λr₀) 最大相对偏差 %.3g。":
 ("T was taken from the file. The rows give r₀ / scale = %.9g m; using r₀ = %.9g m and scale %.9g. The largest relative deviation between ΔP and 2T × scale / (λr₀) is %.3g.",
  "T はファイルの値を使用しました。各行から r₀ / 倍率 = %.9g m が得られ、r₀ = %.9g m、倍率 %.9g を採用しました。ΔP と 2T × 倍率 / (λr₀) の最大相対偏差は %.3g です。"),
"保存SVG草稿后，可生成、预览并显式添加候选气球。":
 ("After you save the SVG draft, you can generate and preview a candidate balloon and add it explicitly.",
  "SVGの下書きを保存すると、候補の風船を生成してプレビューし、明示的に追加できます。"),
"保留原颈部时请将颈长保持为1.00倍，或选择标准气嘴。":
 ("To keep the original neck, leave the neck length at 1.00×, or choose a standard nozzle.",
  "元の首を残す場合は、首の長さを 1.00 倍のままにするか、標準の空気口を選んでください。"),
"候选包超出文件大小限制。":
 ("The candidate package exceeds the file size limit.", "候補パッケージがファイルサイズの上限を超えています。"),
"候选发布的磁盘空间不足，原草稿和当前候选已保留。":
 ("Not enough disk space to publish the candidate. The original draft and current candidate are kept.",
  "候補を公開するためのディスク空き容量が足りません。元の下書きと現在の候補は残っています。"),
"候选状态见生成结果":
 ("See the generated result for the candidate status", "候補の状態は生成結果をご覧ください"),
"关闭将取消正在进行的生成；已经发布的结果保留。":
 ("Closing cancels any generation in progress; results already published are kept.",
  "閉じると進行中の生成はキャンセルされます。公開済みの結果は残ります。"),
"取消生成": ("Cancel Generation", "生成をキャンセル"),
"受信任生成器未配置或已改变。请联系构建提供者，原草稿保留。":
 ("The trusted generator is not configured or has changed. Contact the build provider. The original draft is kept.",
  "信頼済みジェネレーターが未設定、または変更されています。ビルドの提供元に連絡してください。元の下書きは残っています。"),
"另存为新曲线": ("Save as New Curve", "新しい曲線として保存"),
"另补固定首点 λ = 1, T = 0。":
 ("A fixed first point λ = 1, T = 0 was added.", "固定の先頭点 λ = 1, T = 0 を追加しました。"),
"只能添加为副本。": ("It can only be added as a copy.", "コピーとしてのみ追加できます。"),
"启用草稿生成": ("Enable Draft Generation", "下書きの生成を有効にする"),
"图案配置…": ("Pattern Settings…", "パターン設定…"),
"导入曲线库或 CSV…": ("Import Curve Library or CSV…", "曲線ライブラリまたは CSV を読み込む…"),
"工具文件不是普通文件或超出读取限制。":
 ("The tool file is not a regular file or exceeds the read limit.",
  "ツールのファイルが通常のファイルではないか、読み取り上限を超えています。"),
"工具路径必须为真实目录，不能是符号链接。":
 ("The tool path must be a real directory, not a symbolic link.",
  "ツールのパスは実際のフォルダである必要があり、シンボリックリンクは使えません。"),
"工具输出超出限制。": ("The tool output exceeds the limit.", "ツールの出力が上限を超えています。"),
"已保存的草稿已改变，请关闭并重新打开最新版本。":
 ("The saved draft has changed. Close this and reopen the latest version.",
  "保存済みの下書きが変更されています。閉じて最新版を開き直してください。"),
"已保留候选选择，但当前运行世界拒绝创建；没有替换原有气球。":
 ("The candidate selection was kept, but the running world refused to create it. No existing balloon was replaced.",
  "候補の選択は保持されましたが、実行中のワールドが作成を拒否しました。既存の風船は置き換えられていません。"),
"已有检查记录，候选可用性见生成结果":
 ("A check record exists; see the generated result for whether the candidate is usable",
  "確認記録があります。候補が使えるかどうかは生成結果をご覧ください"),
"已添加候选气球，可从现有新增气球菜单再次选择。":
 ("Candidate balloon added. You can choose it again from the existing Add Balloon menu.",
  "候補の風船を追加しました。既存の風船追加メニューからもう一度選べます。"),
"已生成候选；未作完整动态认证。":
 ("Candidate generated; full dynamic certification has not been performed.",
  "候補を生成しました。完全な動的認証は行われていません。"),
"开机启动尚未生效。请在系统设置的登录项里批准；若没有此项，先关闭再重新开启。":
 ("Launch at login is not active yet. Approve it in System Settings under Login Items; if it is not listed, turn it off and on again.",
  "ログイン時の起動はまだ有効になっていません。システム設定のログイン項目で許可してください。項目がない場合は、いったんオフにしてからオンにし直してください。"),
"当前生成配方不支持孔洞。原草稿保留。":
 ("The current generation recipe does not support holes. The original draft is kept.",
  "現在の生成レシピは穴に対応していません。元の下書きは残っています。"),
"当前运行路径暂不支持此操作；设置与入口保留":
 ("This action is not supported in the current session; the setting and entry point are kept",
  "この操作は現在のセッションでは未対応です。設定と入口は残っています"),
"形状空间不足以满足生成带区约束。请调整形状或连接高度。":
 ("The shape does not leave enough room for the generation band constraints. Adjust the shape or the connection height.",
  "形状の余白が足りず、生成の帯領域の制約を満たせません。形状または接続の高さを調整してください。"),
"必须提供实测原生实现与标准气嘴依赖SHA-256。":
 ("The measured native implementation and the standard nozzle dependency SHA-256 are required.",
  "実測済みのネイティブ実装と標準空気口の依存関係の SHA-256 が必要です。"),
"放弃修改": ("Discard Changes", "変更を破棄"),
"放弃未保存的修改？": ("Discard unsaved changes?", "保存されていない変更を破棄しますか？"),
"文件无 T 列：按 T = ΔP × λ × r₀ / (2 × 倍率) 换算，r₀ = %.9g m、倍率 %.9g。":
 ("The file has no T column: T was computed as T = ΔP × λ × r₀ / (2 × scale), with r₀ = %.9g m and scale %.9g.",
  "ファイルに T 列がないため、T = ΔP × λ × r₀ / (2 × 倍率) で換算しました（r₀ = %.9g m、倍率 %.9g）。"),
"无图案": ("No Pattern", "パターンなし"),
"无法识别此 BalloonSpace 文件。":
 ("This BalloonSpace file is not recognized.", "この BalloonSpace ファイルを認識できません。"),
"既有检查未通过，候选可用性见生成结果":
 ("An existing check did not pass; see the generated result for whether the candidate is usable",
  "既存の確認に合格していません。候補が使えるかどうかは生成結果をご覧ください"),
"未认证候选的标准轮廓预览":
 ("Standard outline preview of the uncertified candidate", "未認証候補の標準輪郭プレビュー"),
"未认证候选的隔离物理体轮廓预览":
 ("Isolated physics-body outline preview of the uncertified candidate", "未認証候補の分離した物理ボディの輪郭プレビュー"),
"材料候选支持的颈部柔软度：50":
 ("Neck softness supported by material candidates: 50", "素材候補が対応する首のやわらかさ：50"),
"标准种子输入绑定不匹配。":
 ("The standard seed input binding does not match.", "標準シード入力の対応付けが一致しません。"),
"检查未完成，候选可用性见生成结果":
 ("The check is not finished; see the generated result for whether the candidate is usable",
  "確認が完了していません。候補が使えるかどうかは生成結果をご覧ください"),
"正在取消生成，等待任务结束…":
 ("Cancelling generation; waiting for the task to finish…", "生成をキャンセルしています。タスクの終了を待っています…"),
"正在检查受信任生成器及已有结果…":
 ("Checking the trusted generator and existing results…", "信頼済みジェネレーターと既存の結果を確認しています…"),
"正在生成并检查候选…":
 ("Generating and checking the candidate…", "候補を生成して確認しています…"),
"此候选不提供轮廓预览。":
 ("This candidate has no outline preview.", "この候補には輪郭プレビューがありません。"),
"此候选当前使用既有 World1 后端；请在 SVG 开发构建中使用 --legacy-world1-backend。":
 ("This candidate currently uses the existing World1 backend; use --legacy-world1-backend in an SVG development build.",
  "この候補は現在、既存の World1 バックエンドを使用しています。SVG 開発ビルドで --legacy-world1-backend を使ってください。"),
"此形状已有不同内容正在使用，不能静默替换。请用「另存为新形状」保存后重新生成，再添加。":
 ("A different version of this shape is already in use and cannot be replaced silently. Save it with “Save as New Shape”, generate again, then add it.",
  "この形状は内容の異なるものがすでに使われており、黙って置き換えることはできません。「新しい形状として保存」で保存し、もう一度生成してから追加してください。"),
"此构建不提供草稿生成。":
 ("This build does not provide draft generation.", "このビルドでは下書きの生成を利用できません。"),
"此结果属于先前保存的草稿。保存修改后可重新生成。":
 ("This result belongs to a previously saved draft. Save your changes to generate again.",
  "この結果は以前に保存した下書きのものです。変更を保存すると、もう一度生成できます。"),
"此草稿已有生成任务，请等待其结束。":
 ("This draft already has a generation task; wait for it to finish.", "この下書きにはすでに生成タスクがあります。終了までお待ちください。"),
"气嘴连接处的几何顺序不符合生成条件。请调整形状或连接高度。":
 ("The geometry order at the nozzle connection does not meet the generation requirements. Adjust the shape or the connection height.",
  "空気口の接続部分のジオメトリの順序が生成条件を満たしていません。形状または接続の高さを調整してください。"),
"添加此候选气球": ("Add This Candidate Balloon", "この候補の風船を追加"),
"物理模拟已停止，无法从存档恢复":
 ("The physics simulation has stopped and cannot be restored from the save", "物理シミュレーションが停止したため、保存データから復元できません"),
"现有存档未被改动。请退出后重新打开 BalloonSpace。":
 ("The existing save is unchanged. Quit and reopen BalloonSpace.", "既存の保存データは変更されていません。終了してから BalloonSpace を開き直してください。"),
"现有生成工具无法处理此输入。原草稿已保留；诊断细节已记录在工具回执中。":
 ("The existing generation tool cannot process this input. The original draft is kept; diagnostic details are recorded in the tool receipt.",
  "既存の生成ツールはこの入力を処理できません。元の下書きは残っています。診断の詳細はツールの受領記録に残されています。"),
"生成/查看结果": ("Generate / View Results", "生成／結果を表示"),
"生成仅在明确启用后运行。":
 ("Generation runs only after you explicitly enable it.", "生成は、明示的に有効にした場合にのみ実行されます。"),
"生成器就绪。请先保存所有修改。":
 ("The generator is ready. Save all your changes first.", "ジェネレーターの準備ができました。先にすべての変更を保存してください。"),
"生成工具回执格式无效。":
 ("The generation tool receipt format is invalid.", "生成ツールの受領記録の形式が無効です。"),
"生成工具异常退出；原草稿已保留。":
 ("The generation tool exited abnormally. The original draft is kept.", "生成ツールが異常終了しました。元の下書きは残っています。"),
"生成工具输出SHA-256不匹配。":
 ("The generation tool output SHA-256 does not match.", "生成ツールの出力の SHA-256 が一致しません。"),
"生成工具输出超出限制。":
 ("The generation tool output exceeds the limit.", "生成ツールの出力が上限を超えています。"),
"生成已取消。原草稿和已有结果保留。":
 ("Generation cancelled. The original draft and existing results are kept.", "生成をキャンセルしました。元の下書きと既存の結果は残っています。"),
"生成未认证候选": ("Generate Uncertified Candidate", "未認証の候補を生成"),
"生成资产必须是完整JSON对象。":
 ("The generated asset must be a complete JSON object.", "生成されたアセットは完全な JSON オブジェクトである必要があります。"),
"生成资产来源绑定不匹配。":
 ("The generated asset source binding does not match.", "生成されたアセットの元データの対応付けが一致しません。"),
"生成超时。原草稿和已有结果保留。":
 ("Generation timed out. The original draft and existing results are kept.", "生成がタイムアウトしました。元の下書きと既存の結果は残っています。"),
"生成输出未匹配实测标准种子、来源或静态材料；原草稿已保留。":
 ("The generated output does not match the measured standard seed, source or static material. The original draft is kept.",
  "生成結果が、実測済みの標準シード、元データ、または静的な素材と一致しません。元の下書きは残っています。"),
"磁盘空间不足，未启动生成；原草稿已保留。":
 ("Not enough disk space; generation was not started. The original draft is kept.", "ディスクの空き容量が足りないため、生成を開始しませんでした。元の下書きは残っています。"),
"自定义形状": ("Custom Shape", "カスタム形状"),
"运行时绑定回执超出限制。":
 ("The runtime binding receipt exceeds the limit.", "ランタイムの対応付けの受領記録が上限を超えています。"),
"还原到已保存": ("Revert to Saved", "保存済みの状態に戻す"),
"这个文件不是世界存档。":
 ("This file is not a world save.", "このファイルはワールドの保存データではありません。"),
"这里保存SVG轮廓和选择；在生成结果中可显式添加可用候选。":
 ("Save the SVG outline and your selections here; in the generated results you can explicitly add a usable candidate.",
  "ここではSVGの輪郭と選択内容を保存します。使用可能な候補は、生成結果から明示的に追加できます。"),
"选区未明确包含可用气嘴，请调整原颈部选区或选择标准气嘴。":
 ("The selection does not clearly contain a usable nozzle. Adjust the original neck selection or choose a standard nozzle.",
  "選択範囲に使用できる空気口が明確に含まれていません。元の首の選択範囲を調整するか、標準の空気口を選んでください。"),
"随机换一组": ("Shuffle", "ランダムに入れ替え"),
"静态生成配方无效。":
 ("The static generation recipe is invalid.", "静的な生成レシピが無効です。"),
# new strings for task 2
"%@ 已在曲线库中（内容相同），未重复添加。":
 ("%@ is already in the curve library (identical content) and was not added again.",
  "%@ はすでに曲線ライブラリにあります（内容が同じ）。重複して追加していません。"),
"曲线库无法读取，此版本无法显示其中的曲线。文件保持原样，未被改动；为避免覆盖，已禁止修改曲线库。":
 ("The curve library could not be read, so this version cannot show its curves. The file is left exactly as it is; editing the library is disabled so that it is not overwritten.",
  "曲線ライブラリを読み込めないため、このバージョンでは中の曲線を表示できません。ファイルは元のまま変更されていません。上書きを防ぐため、ライブラリの編集は無効になっています。"),
"曲线库无法读取，文件保持原样、未被改动；为避免覆盖，此版本不会修改曲线库。":
 ("The curve library could not be read. The file is left untouched, and this version will not change the library so that it is not overwritten.",
  "曲線ライブラリを読み込めません。ファイルは元のまま変更されていません。上書きを防ぐため、このバージョンではライブラリを変更しません。"),
}
