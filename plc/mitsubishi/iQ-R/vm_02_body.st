(* ======================================= *)
(* faRuby VM *)
(* ======================================= *)
(* 【自動生成】このファイルを直接編集しないでください。 *)
(*   定義: tools/opcode_table.rb *)
(*   生成: tools/kvs_generator.rb  (rake vm_core) *)
(*   編集した場合 test_kvs_generator.rb が失敗します。 *)
(* *)
(* 【ラダーへの置き方】1 スキャンに 1 回呼ぶだけです *)
(*   vm_01_init.st   リセットハンドラ (本体より先) *)
(*   vm_02_body.st   ← このファイル *)
(* *)
(* **ステップのループはこの中にあります。** ラダーの FOR は回数しか *)
(* 指定できず途中で抜けられませんが、ST の FOR は抜けられます。 *)
(* 命令を打ち切る BREAK もそのままステップのループを抜けます。 *)
(* *)
(* D デバイスを使用。 *)
(* *)
(* インスタンスごとに 4000 ワードのブロックを使います。 *)
(*   インスタンス0  D4000-D7999 *)
(* *)
(* 実行中のブロック先頭は Z9 に載っています。 *)
(* ブロック内の位置はオフセットをインデックス修飾で足して指します。 *)
(* どのインスタンスでも同じコードが動くのはこのためです。 *)
(* *)
(* ブロック先頭からのオフセット: *)
(*   VMPC  = PC (プログラムカウンタ) *)
(*   VMSTATUS  = STATUS (0=停止, 1=実行中, 2=完了, 3=エラー) *)
(*   VMERROR  = ERROR *)
(*   VMSTEPSPERCYCLE  = STEPS_PER_CYCLE *)
(*   VMCURRENTOPCODE  = CURRENT_OPCODE (デバッグ用) *)
(*   VMOPERANDA  = operand a *)
(*   VMOPERANDB  = operand b *)
(*   VMOPERANDC  = operand c *)
(*   VMRESETREQ = RESET_REQ (1=リセット要求, vm_init で処理) *)
(*   VMTEMP32 = 32ビット合成スクラッチ 下位ワード *)
(*   VMTEMP32HI = 32ビット合成スクラッチ 上位ワード *)
(*          D は無サフィックスだと16ビット符号なしのため、負値や *)
(*          65535 超の即値は一旦この2ワードに置いてから .L で読む *)
(*   VMREGBASE = REG_BASE (レジスタ窓の先頭。呼び出しでずれる) *)
(*   VMCURBYTECODE = 実行中の irep のバイトコード先頭 *)
(*   VMCURPOOL = 実行中の irep の定数プール先頭 *)
(*   VMCURSYMBOLS = 実行中の irep のシンボル表先頭 *)
(*   VMARRAYSP = ARRAY_SP (次に渡す配列スロット。返さないので減らない) *)
(*   +76~ = レジスタスタック (値スロット 4ワード/レジスタ) *)
(*   +396~ = 呼び出しスタック (10ワード/段) *)
(*   +556~ = メソッド表 (クラス 8 × 名前 32) *)
(*   +812~ = 汎用グローバル変数 (値スロット 4ワード/変数) *)
(*   +2012~ = 配列プール (52ワード/スロット: 要素数 + 予備 + 要素12個) *)
(*          見出しの +1 が回収の印 (0 = 未到達、それ以外は到達したときの型タグ) *)
(*   +3676~ = GC 作業領域 (12ワード。空き表を使い切ったときだけ走る) *)
(*          +11 が空き表のしおり (32 以上 = 空き表は空) *)
(* *)
(* 実行中に変わらないものは ZR のバンク 0 (ZR0 から) に置く。 *)
(* **基点をリテラルで書いて相対で指すので、バンクの切り替えは要らない。** *)
(* ホストも同じアドレスで書くため食い違わない (memory.fixed_bank)。 *)
(* インスタンス0のブロックは ZR0-ZR32767: *)
(*   ZR0~ = IREPテーブル (8ワード/irep) *)
(*   ZR3072~ = バイトコード (1バイト/1ワード) *)
(*   ZR23072~ = 定数プール (値スロット 4ワード/エントリ) *)
(*   ZR24672~ = シンボル表 (4ワード/エントリ) *)
(* *)
(* バイトコード・定数プール・シンボル表は全 irep で 1 つの領域を分け合う。 *)
(* irep ごとの位置は IREP テーブルにあり、切り替え時に VM 状態へ写す。 *)
(* そのため上のアドレスは領域の先頭であって、実行中の位置ではない。 *)
(* **インスタンスごとに位置が違うため、EM38:Z9 から引く。** *)
(* *)
(* Z1-Z9 を使用 (Z11/Z12 は特別な用途があり使用不可、Z10 は未使用) *)
(*   Z はラダーと共有する資源のため、スクリプトの先頭で退避し末尾で復元する。 *)
(*   faRuby の実行前後で Z の内容は変わらない。 *)
(*   退避先 D4021-D4029 (インスタンスループの外なので絶対アドレス) *)
(* *)
(* 【重要】インデックス修飾と型サフィックスの順序 *)
(*   正: EM0.L:Z1   デバイスに .L が付く → 32ビットアクセス *)
(*   誤: EM0:Z1.L   .L がインデックスレジスタ Z1 に結合してしまい、 *)
(*                  エラーにならないまま16ビットアクセスになる *)
(*   インデックスの刻み幅は .L でも 1 ワード。下位ワードが先。 *)

(* インデックスレジスタの退避 *)
(* Z はラダーと共有する資源のため、faRuby の実行前後で *)
(* 内容が変わらないようにする (1スキャンにつき1回) *)
VMZSAVE[0] := Z1;
VMZSAVE[1] := Z2;
VMZSAVE[2] := Z3;
VMZSAVE[3] := Z4;
VMZSAVE[4] := Z5;
VMZSAVE[5] := Z6;
VMZSAVE[6] := Z7;
VMZSAVE[7] := Z8;
VMZSAVE[8] := Z9;

(* ブロックの先頭を Z9 に載せる *)
Z9 := 4000;

(* === 経過時間とクロックパルス === *)
(* パルスを値スロットに写すので、Ruby からは真偽値として読める *)
(* **SM409 だけは立ち上がりも数え、10ms ずつ足す** *)
(* **スキャンタイムが周期の半分を超えると取りこぼす** *)
IF VMTICKPULSE10 THEN
  IF VMTICKPREV = 0 THEN
    VMTICKSL := VMTICKSL + 10;
  END_IF;
  VMTICKPREV := 1;
  VMW61 := 1;
  VMCLOCK10MS := 3;
ELSE
  VMTICKPREV := 0;
  VMW61 := 0;
  VMCLOCK10MS := 2;
END_IF;
IF VMTICKPULSE100 THEN
  VMW65 := 1;
  VMCLOCK100MS := 3;
ELSE
  VMW65 := 0;
  VMCLOCK100MS := 2;
END_IF;
IF VMTICKPULSE1000 THEN
  VMW69 := 1;
  VMCLOCK1S := 3;
ELSE
  VMW69 := 0;
  VMCLOCK1S := 2;
END_IF;

(* 1 スキャンぶんのステップ。**BREAK はこのループを抜ける** *)
FOR VMLOOPCOUNTER := 1 TO VMSTEPSPERCYCLE DO

  (* 止まっていたら残りは回らない *)
  IF VMSTATUS <> 1 THEN
    EXIT;
  END_IF;

  (* === FETCH OPCODE === *)
  VMCURRENTOPCODE := VMCODE[VMPC + VMCURBYTECODE];
  VMPC := VMPC + 1;
  (* レジスタ窓の先頭をスロット単位に直す (添字に使う) *)
  VMREGSLOT := VMREGBASE / 4;
  VMSTEPCOUNTL := VMSTEPCOUNTL + 1;   (* 累計実行命令数 *)

  (* OP_GETIV: R[a] = @名前 (OP_GETGV の枝へ) *)
  IF VMCURRENTOPCODE = 25 THEN
    VMCURRENTOPCODE := 21;
  END_IF;

  (* OP_SETIV: @名前 = R[a] (OP_SETGV の枝へ) *)
  IF VMCURRENTOPCODE = 26 THEN
    VMCURRENTOPCODE := 22;
  END_IF;

  (* OP_GETCV: R[a] = @@名前 (OP_GETGV の枝へ) *)
  IF VMCURRENTOPCODE = 27 THEN
    VMCURRENTOPCODE := 21;
  END_IF;

  (* OP_SETCV: @@名前 = R[a] (OP_SETGV の枝へ) *)
  IF VMCURRENTOPCODE = 28 THEN
    VMCURRENTOPCODE := 22;
  END_IF;

  (* OP_SSEND: self をレシーバ位置に置いて OP_SEND へ *)
  IF VMCURRENTOPCODE = 45 THEN
    (* オペランド a を覗く。枝の中で読み直すので PC は進めない *)
    VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
    (* self をレシーバ位置に置く (mruby の regs[a] = regs[0]) *)
    VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + 0].SLNUM;
    VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := VMSLOT[VMREGSLOT + 0].SLTAG;
    VMCURRENTOPCODE := 47;
  END_IF;

  (* OP_SSENDB: self をレシーバ位置に置いて OP_SENDB へ *)
  IF VMCURRENTOPCODE = 46 THEN
    (* オペランド a を覗く。枝の中で読み直すので PC は進めない *)
    VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
    (* self をレシーバ位置に置く (mruby の regs[a] = regs[0]) *)
    VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + 0].SLNUM;
    VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := VMSLOT[VMREGSLOT + 0].SLTAG;
    VMCURRENTOPCODE := 48;
  END_IF;

  IF VMCURRENTOPCODE <= 8 THEN
    (* オペコード 0x00 - 0x08 *)
    IF VMCURRENTOPCODE = 0 THEN
      (* OP_NOP (Z): 何もしない *)
      VMEXT2 := 0;

    ELSIF VMCURRENTOPCODE = 1 THEN
      (* OP_MOVE (BB): R[a] = R[b] *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMEXT2 := 0;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDB].SLNUM;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := VMSLOT[VMREGSLOT + VMOPERANDB].SLTAG;

    ELSIF VMCURRENTOPCODE = 2 THEN
      (* OP_LOADL (BB): R[a] = Pool[b] *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMEXT2 := 0;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMFSLOT[(VMCURPOOL) / 4 + VMOPERANDB].SLNUM;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := VMFSLOT[(VMCURPOOL) / 4 + VMOPERANDB].SLTAG;

    ELSIF VMCURRENTOPCODE = 3 THEN
      (* OP_LOADI (BB): R[a] = b (符号なし) *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMEXT2 := 0;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(VMOPERANDB);
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;

    ELSIF VMCURRENTOPCODE = 4 THEN
      (* OP_LOADINEG (BB): R[a] = -b *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMEXT2 := 0;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0 - INT_TO_DINT(VMOPERANDB);
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;

    ELSIF VMCURRENTOPCODE = 5 THEN
      (* OP_LOADI__1 (B): R[a] = -1 *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := -1;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;

    ELSIF VMCURRENTOPCODE = 6 THEN
      (* OP_LOADI_0 (B): R[a] = 0 *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;

    ELSIF VMCURRENTOPCODE = 7 THEN
      (* OP_LOADI_1 (B): R[a] = 1 *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;

    ELSIF VMCURRENTOPCODE = 8 THEN
      (* OP_LOADI_2 (B): R[a] = 2 *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 2;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;

    ELSE
      (* 未知のオペコード: エラー *)
      VMSTATUS := 3;
      VMERROR := VMCURRENTOPCODE;
      EXIT;

    END_IF;
  ELSIF VMCURRENTOPCODE <= 17 THEN
    (* オペコード 0x09 - 0x11 *)
    IF VMCURRENTOPCODE = 9 THEN
      (* OP_LOADI_3 (B): R[a] = 3 *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 3;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;

    ELSIF VMCURRENTOPCODE = 10 THEN
      (* OP_LOADI_4 (B): R[a] = 4 *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 4;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;

    ELSIF VMCURRENTOPCODE = 11 THEN
      (* OP_LOADI_5 (B): R[a] = 5 *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 5;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;

    ELSIF VMCURRENTOPCODE = 12 THEN
      (* OP_LOADI_6 (B): R[a] = 6 *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 6;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;

    ELSIF VMCURRENTOPCODE = 13 THEN
      (* OP_LOADI_7 (B): R[a] = 7 *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 7;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;

    ELSIF VMCURRENTOPCODE = 14 THEN
      (* OP_LOADI16 (BS): R[a] = signed16(b) *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      (* 16bit big-endian: hi byte, lo byte *)
      Z3 := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      Z4 := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := Z3 * 256 + Z4;
      VMEXT2 := 0;
      (* 16ビット値を符号拡張して32ビットスクラッチに置く *)
      VMTEMP32L := INT_TO_DINT(VMOPERANDB);
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;

    ELSIF VMCURRENTOPCODE = 15 THEN
      (* OP_LOADI32 (BSS): R[a] = (b<<16)+c *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      (* 16bit big-endian: hi byte, lo byte *)
      Z3 := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      Z4 := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := Z3 * 256 + Z4;
      (* 16bit big-endian: hi byte, lo byte *)
      Z3 := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      Z4 := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDC := Z3 * 256 + Z4;
      VMEXT2 := 0;
      (* 上位 * 65536 は16ビット演算になり桁上がりが落ちるため、 *)
      (* 下位/上位ワードを並べて32ビットとして読む *)
      VMTEMP32 := VMOPERANDC;
      VMTEMP32HI := VMOPERANDB;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;

    ELSIF VMCURRENTOPCODE = 16 THEN
      (* OP_LOADSYM (BB): R[a] = symbols[b] (シンボル) *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMEXT2 := 0;
      (* シンボル表参照 (4ワード/エントリ) *)
      Z3 := VMOPERANDB * 4 + VMCURSYMBOLS;
      Z5 := ZR0Z3;   (* メソッド番号 *)
      Z7 := Z3 + 2;
      Z8 := ZR0Z7;   (* 引数の数 *)
      Z7 := Z3 + 3;
      Z4 := ZR0Z7;   (* シンボル種別 *)
      IF Z4 <> 2 THEN
        (* デバイス名や変数名はシンボルとして扱えない *)
        VMSTATUS := 3;
        VMERROR := 3;
        EXIT;
      END_IF;
      Z3 := Z3 + 1;
      Z6 := ZR0Z3;   (* シンボルの通し番号 *)
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(Z6);
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 6;

    ELSIF VMCURRENTOPCODE = 17 THEN
      (* OP_LOADNIL (B): R[a] = nil *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 1;

    ELSE
      (* 未知のオペコード: エラー *)
      VMSTATUS := 3;
      VMERROR := VMCURRENTOPCODE;
      EXIT;

    END_IF;
  ELSIF VMCURRENTOPCODE <= 28 THEN
    (* オペコード 0x12 - 0x1C *)
    IF VMCURRENTOPCODE = 18 THEN
      (* OP_LOADSELF (B): R[a] = self (R[0]) *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      (* self は R[0]。クラス本体ではそのクラス *)
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + 0].SLNUM;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := VMSLOT[VMREGSLOT + 0].SLTAG;

    ELSIF VMCURRENTOPCODE = 19 THEN
      (* OP_LOADT (B): R[a] = true *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;

    ELSIF VMCURRENTOPCODE = 20 THEN
      (* OP_LOADF (B): R[a] = false *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;

    ELSIF VMCURRENTOPCODE = 21 THEN
      (* OP_GETGV (BB): R[a] = global[symbols[b]] *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMEXT2 := 0;
      (* シンボル表参照 (4ワード/エントリ) *)
      Z3 := VMOPERANDB * 4 + VMCURSYMBOLS;
      Z4 := Z3 + 1;
      Z5 := ZR0Z3;
      Z6 := ZR0Z4;
      Z7 := Z3 + 2;
      Z8 := ZR0Z7;
      Z7 := Z3 + 3;
      Z1 := ZR0Z7;   (* シンボル種別 *)
      (* レジスタアドレス *)
      (* 種別で 4 つに分ける。いちばん多い普通のデバイスがここで決まる *)
      IF Z1 = 0 THEN
        (* デバイスタイプ別読み取り *)
        (* ワードデバイス (EM, DM, ZF): Z8 (access_type) で幅を選ぶ *)
        (*   2=.L(32bit符号付き) *)
        (*   1=.U(16bit符号なし) *)
        (*   3=.D(32bit符号なし) *)
        (*   4=.F(実数) *)
        (*   それ以外=.S(16bit符号付き/既定) *)
        (* ビットデバイス (M, L, B, X, Y): ON→true, OFF→false *)
        (*   整数の 1/0 ではなく真偽値。0 は Ruby では真なので、 *)
        (*   整数にすると if $MR10 が常に成立してしまう *)
        IF Z5 = 0 THEN
          IF Z8 = 2 THEN
            VMTEMP32 := D0Z6;
            VMTEMP32HI := D1Z6;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          ELSIF Z8 = 1 THEN
            VMTEMP32L := INT_TO_DINT(D0Z6);
            IF VMTEMP32L < 0 THEN
              VMTEMP32L := VMTEMP32L + 65536;
            END_IF;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          ELSIF Z8 = 3 THEN
            VMTEMP32 := D0Z6;
            VMTEMP32HI := D1Z6;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          ELSIF Z8 = 4 THEN
            VMTEMP32 := D0Z6;
            VMTEMP32HI := D1Z6;
            VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32F;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(D0Z6);
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          END_IF;
        ELSIF Z5 = 1 THEN
          IF Z8 = 2 THEN
            VMTEMP32 := W0Z6;
            VMTEMP32HI := W1Z6;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          ELSIF Z8 = 1 THEN
            VMTEMP32L := INT_TO_DINT(W0Z6);
            IF VMTEMP32L < 0 THEN
              VMTEMP32L := VMTEMP32L + 65536;
            END_IF;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          ELSIF Z8 = 3 THEN
            VMTEMP32 := W0Z6;
            VMTEMP32HI := W1Z6;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          ELSIF Z8 = 4 THEN
            VMTEMP32 := W0Z6;
            VMTEMP32HI := W1Z6;
            VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32F;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(W0Z6);
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          END_IF;
        ELSIF Z5 = 2 THEN
          IF Z8 = 2 THEN
            VMTEMP32 := R0Z6;
            VMTEMP32HI := R1Z6;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          ELSIF Z8 = 1 THEN
            VMTEMP32L := INT_TO_DINT(R0Z6);
            IF VMTEMP32L < 0 THEN
              VMTEMP32L := VMTEMP32L + 65536;
            END_IF;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          ELSIF Z8 = 3 THEN
            VMTEMP32 := R0Z6;
            VMTEMP32HI := R1Z6;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          ELSIF Z8 = 4 THEN
            VMTEMP32 := R0Z6;
            VMTEMP32HI := R1Z6;
            VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32F;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(R0Z6);
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          END_IF;
        ELSIF Z5 = 3 THEN
          IF Z8 = 2 THEN
            VMTEMP32 := ZR0Z6;
            VMTEMP32HI := ZR1Z6;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          ELSIF Z8 = 1 THEN
            VMTEMP32L := INT_TO_DINT(ZR0Z6);
            IF VMTEMP32L < 0 THEN
              VMTEMP32L := VMTEMP32L + 65536;
            END_IF;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          ELSIF Z8 = 3 THEN
            VMTEMP32 := ZR0Z6;
            VMTEMP32HI := ZR1Z6;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          ELSIF Z8 = 4 THEN
            VMTEMP32 := ZR0Z6;
            VMTEMP32HI := ZR1Z6;
            VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32F;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(ZR0Z6);
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          END_IF;
        ELSIF Z5 = 4 THEN
          IF Z8 = 5 THEN
            IF M0Z6 THEN
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
            ELSE
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
            END_IF;
          ELSE
            IF Z8 = 2 THEN
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := K8M0Z6;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 1 THEN
              VMTEMP32L := INT_TO_DINT(K4M0Z6);
              IF VMTEMP32L < 0 THEN
                VMTEMP32L := VMTEMP32L + 65536;
              END_IF;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 3 THEN
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := K8M0Z6;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 4 THEN
              VMTEMP32L := K8M0Z6;
              VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32F;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
            ELSE
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(K4M0Z6);
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            END_IF;
          END_IF;
        ELSIF Z5 = 5 THEN
          IF Z8 = 5 THEN
            IF L0Z6 THEN
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
            ELSE
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
            END_IF;
          ELSE
            IF Z8 = 2 THEN
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := K8L0Z6;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 1 THEN
              VMTEMP32L := INT_TO_DINT(K4L0Z6);
              IF VMTEMP32L < 0 THEN
                VMTEMP32L := VMTEMP32L + 65536;
              END_IF;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 3 THEN
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := K8L0Z6;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 4 THEN
              VMTEMP32L := K8L0Z6;
              VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32F;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
            ELSE
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(K4L0Z6);
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            END_IF;
          END_IF;
        ELSIF Z5 = 6 THEN
          IF Z8 = 5 THEN
            IF B0Z6 THEN
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
            ELSE
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
            END_IF;
          ELSE
            IF Z8 = 2 THEN
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := K8B0Z6;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 1 THEN
              VMTEMP32L := INT_TO_DINT(K4B0Z6);
              IF VMTEMP32L < 0 THEN
                VMTEMP32L := VMTEMP32L + 65536;
              END_IF;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 3 THEN
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := K8B0Z6;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 4 THEN
              VMTEMP32L := K8B0Z6;
              VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32F;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
            ELSE
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(K4B0Z6);
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            END_IF;
          END_IF;
        ELSIF Z5 = 7 THEN
          IF Z8 = 5 THEN
            IF X0Z6 THEN
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
            ELSE
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
            END_IF;
          ELSE
            IF Z8 = 2 THEN
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := K8X0Z6;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 1 THEN
              VMTEMP32L := INT_TO_DINT(K4X0Z6);
              IF VMTEMP32L < 0 THEN
                VMTEMP32L := VMTEMP32L + 65536;
              END_IF;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 3 THEN
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := K8X0Z6;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 4 THEN
              VMTEMP32L := K8X0Z6;
              VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32F;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
            ELSE
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(K4X0Z6);
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            END_IF;
          END_IF;
        ELSIF Z5 = 8 THEN
          IF Z8 = 5 THEN
            IF Y0Z6 THEN
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
            ELSE
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
            END_IF;
          ELSE
            IF Z8 = 2 THEN
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := K8Y0Z6;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 1 THEN
              VMTEMP32L := INT_TO_DINT(K4Y0Z6);
              IF VMTEMP32L < 0 THEN
                VMTEMP32L := VMTEMP32L + 65536;
              END_IF;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 3 THEN
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := K8Y0Z6;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 4 THEN
              VMTEMP32L := K8Y0Z6;
              VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32F;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
            ELSE
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(K4Y0Z6);
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            END_IF;
          END_IF;
        ELSE
          VMSTATUS := 3;
          VMERROR := 21;
          EXIT;
        END_IF;
      ELSIF Z1 = 5 THEN
        (* 汎用グローバルは値スロット。型タグごと写す *)
        Z3 := Z6;
        VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[(Z3 - 4000) / 4].SLNUM;
        VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := VMSLOT[(Z3 - 4000) / 4].SLTAG;
      ELSIF Z1 = 7 THEN
        (* インスタンス変数はレシーバの中。self のスロットの Z5 番目 *)
        Z3 := (VMSLOTW[VMREGSLOT + 0].SLW0 - 1) * 52 + 6012 + 4;
        Z3 := Z3 + Z5 * 4;
        VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[(Z3 - 4000) / 4].SLNUM;
        VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := VMSLOT[(Z3 - 4000) / 4].SLTAG;
      ELSIF Z1 = 1 THEN
        (* デバイス族。読み書きせず参照値を作る ($DM[i] の $DM の部分) *)
        VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0 := Z6;   (* ベースアドレス *)
        VMSLOTW[VMREGSLOT + VMOPERANDA].SLW1 := Z5 + Z8 * 16;   (* 種別 + 幅 *)
        VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 11;
      ELSE
        (* 文字列を読めるのは D / W / R / ZR だけ *)
        (* **この検査は FOR の外に置く。** 中の BREAK は FOR を抜けるだけで *)
        (* 命令ループから出られず、エラーを書いてもそのまま走り続ける *)
        IF Z5 > 3 THEN
          VMSTATUS := 3;
          VMERROR := 21;
          EXIT;
        END_IF;
        VMSTRTEMP := Z8 / 16;   (* 桁数 = バイト数 *)
        IF VMSTRTEMP = 0 THEN
          (* 桁の無い T は読めない。長さが決まらない *)
          VMSTATUS := 3;
          VMERROR := 21;
          EXIT;
        END_IF;
        IF VMSTRTEMP > 96 THEN
          (* 1 スロットに収まらない桁数 *)
          VMSTATUS := 3;
          VMERROR := 10;
          EXIT;
        END_IF;
        (* プールの空きスロットを決める *)
        IF VMARRAYSP >= 32 THEN
          (* 順に渡すぶんは尽きた。前の走査が残した空き表から配る *)
          (* 空き表から配る。32 なら尽きた印 *)
          VMW3677 := 32;
          (* アドレスを載せる Z を 1 本借りる *)
          VMW3681 := Z6;
          (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
          IF VMW3687 < 32 THEN
            FOR VMW3676 := VMW3687 TO 31 DO
              (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
              Z6 := VMW3676 * 52 + 6012;
              (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
              IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                VMW3677 := VMW3676;
              END_IF;
            END_FOR;
          END_IF;
          (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
          VMW3687 := VMW3677 + 1;
          (* 借りた Z を返す *)
          Z6 := VMW3681;
          IF VMW3677 >= 32 THEN
            (* 空き表も尽きた。**ここで初めて走査する** *)
            (* --- 回収 (使い切ったときだけ走る) --- *)
            (* アドレスを載せる Z を 2 本借りる。確保の場所ごとに空きが違う *)
            VMW3681 := Z6;
            VMW3682 := Z7;
            (* 印と走査済みを消す *)
            FOR VMW3676 := 0 TO 31 DO
              Z6 := VMW3676 * 52 + 6012;
              D1Z6 := 0;
              D2Z6 := 0;
            END_FOR;
            (* ルート。レジスタ全 80 個と汎用グローバル 300 個 *)
            (* **窓ではなく物理的な全レジスタ。** 外側のフレームの値も生きている *)
            FOR VMW3676 := 0 TO 379 DO
              IF VMW3676 < 80 THEN
                Z7 := VMW3676 * 4 + 4076;
              ELSE
                Z7 := (VMW3676 - 80) * 4 + 4812;
              END_IF;
              VMW3678 := D0Z7;
              IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                IF VMW3678 = 9 THEN
                  (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                  (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                  Z6 := (D1Z7) * 52 + 6012;
                  IF D1Z6 = 0 THEN
                    D1Z6 := 8;
                    VMW3680 := 1;
                  END_IF;
                  Z6 := (D2Z7) * 52 + 6012;
                  IF D1Z6 = 0 THEN
                    D1Z6 := 8;
                    VMW3680 := 1;
                  END_IF;
                ELSIF VMW3678 = 10 THEN
                  (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                  IF D1Z7 > 0 THEN
                    Z6 := (D1Z7 - 1) * 52 + 6012;
                    IF D1Z6 = 0 THEN
                      D1Z6 := 10;
                      VMW3680 := 1;
                    END_IF;
                  END_IF;
                ELSE
                  (* 文字列と配列。値がそのままスロット番号 *)
                  Z6 := (D1Z7) * 52 + 6012;
                  IF D1Z6 = 0 THEN
                    D1Z6 := VMW3678;
                    VMW3680 := 1;
                  END_IF;
                END_IF;
              END_IF;
            END_FOR;
            (* 確保してレジスタへ書くまでのスロット。**まだどこからも届かない** *)
            (* 1 つの命令で 2 つ取るところ (ハッシュ) で要る。0 なら無し *)
            IF VMW3679 > 0 THEN
              Z6 := (VMW3679 - 1) * 52 + 6012;
              IF D1Z6 = 0 THEN
                D1Z6 := 8;
                VMW3680 := 1;
              END_IF;
            END_IF;
            (* 到達性を伝播する。印の付いたスロットの中身も辿る *)
            (* **印が増えなくなったら空回りします。** 最悪 32 周 *)
            (* **BREAK は使いません。** 命令ループの BREAK と違って内側の FOR を *)
            (* 抜けるだけですが、エラーの BREAK と見分けが付かなくなります *)
            (* ルート走査で印が付いているので 1 周は回す *)
            VMW3680 := 1;
            FOR VMW3683 := 0 TO 31 DO
              IF VMW3680 <> 0 THEN
                VMW3680 := 0;
                FOR VMW3676 := 0 TO 31 DO
                  Z6 := VMW3676 * 52 + 6012;
                  (* 見出しのアドレスを覚える。印を付けるときに Z6 が壊れる *)
                  VMW3684 := Z6;
                  VMW3678 := D1Z6;
                  IF VMW3678 <> 0 THEN
                    IF D2Z6 = 0 THEN
                      D2Z6 := 1;
                      (* 文字列の中身はバイト列。辿らない *)
                      IF VMW3678 <> 7 THEN
                        IF VMW3678 = 10 THEN
                          (* インスタンス変数は容量いっぱい使う *)
                          VMW3686 := 12;
                        ELSE
                          (* 配列は要素数まで *)
                          VMW3686 := D0Z6;
                        END_IF;
                        (* **要素数 0 では 1 つも見ない。** 書いていない要素を値スロットと *)
                        (* して読むと、前に入っていた文字列のバイト列が型タグに見え、 *)
                        (* プールの外へ印を書きに行くことがある *)
                        (* 符号なしなので 0 - 1 が 65535 になるのも同じ理由で避ける *)
                        IF VMW3686 > 0 THEN
                          VMW3686 := VMW3686 - 1;
                          (* 要素は値スロットの並び。ルートと同じ手で印を付ける *)
                          FOR VMW3685 := 0 TO VMW3686 DO
                            Z7 := VMW3684 + 4 + VMW3685 * 4;
                            VMW3678 := D0Z7;
                            IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                              IF VMW3678 = 9 THEN
                                (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                                (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                                Z6 := (D1Z7) * 52 + 6012;
                                IF D1Z6 = 0 THEN
                                  D1Z6 := 8;
                                  VMW3680 := 1;
                                END_IF;
                                Z6 := (D2Z7) * 52 + 6012;
                                IF D1Z6 = 0 THEN
                                  D1Z6 := 8;
                                  VMW3680 := 1;
                                END_IF;
                              ELSIF VMW3678 = 10 THEN
                                (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                                IF D1Z7 > 0 THEN
                                  Z6 := (D1Z7 - 1) * 52 + 6012;
                                  IF D1Z6 = 0 THEN
                                    D1Z6 := 10;
                                    VMW3680 := 1;
                                  END_IF;
                                END_IF;
                              ELSE
                                (* 文字列と配列。値がそのままスロット番号 *)
                                Z6 := (D1Z7) * 52 + 6012;
                                IF D1Z6 = 0 THEN
                                  D1Z6 := VMW3678;
                                  VMW3680 := 1;
                                END_IF;
                              END_IF;
                            END_IF;
                          END_FOR;
                        END_IF;
                      END_IF;
                    END_IF;
                  END_IF;
                END_FOR;
              END_IF;
            END_FOR;
            (* **印はここから空き表になる。** しおりを先頭へ戻す *)
            VMW3687 := 0;
            (* 借りた Z を返す *)
            Z6 := VMW3681;
            Z7 := VMW3682;
            (* 空き表から配る。32 なら尽きた印 *)
            VMW3677 := 32;
            (* アドレスを載せる Z を 1 本借りる *)
            VMW3681 := Z6;
            (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
            IF VMW3687 < 32 THEN
              FOR VMW3676 := VMW3687 TO 31 DO
                (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                Z6 := VMW3676 * 52 + 6012;
                (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                  VMW3677 := VMW3676;
                END_IF;
              END_FOR;
            END_IF;
            (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
            VMW3687 := VMW3677 + 1;
            (* 借りた Z を返す *)
            Z6 := VMW3681;
            IF VMW3677 >= 32 THEN
              (* 全スロットが生きている。回収しても足りない *)
              VMSTATUS := 3;
              VMERROR := 10;
              EXIT;
            END_IF;
          END_IF;
        ELSE
          (* まだ順に渡せる *)
          VMW3677 := VMARRAYSP;
        END_IF;
        Z3 := VMW3677 * 52 + 6012;
        D0Z3 := VMSTRTEMP;
        (* ワード単位で写す。並びが同じなので詰め替えは要らない *)
        VMSTRLIMIT := VMSTRTEMP + 1;
        VMSTRLIMIT := VMSTRLIMIT / 2;   (* ワード数 *)
        IF VMSTRLIMIT > 0 THEN
          VMSTRLIMIT := VMSTRLIMIT - 1;
          FOR VMSTRINDEX := 0 TO VMSTRLIMIT DO
            Z4 := VMSTRINDEX + Z6;   (* デバイスの位置 *)
            (* ワードデバイスから 1 ワード。種別は FOR に入る前に検査済み *)
            IF Z5 = 0 THEN
              Z7 := D0Z4;
            ELSIF Z5 = 1 THEN
              Z7 := W0Z4;
            ELSIF Z5 = 2 THEN
              Z7 := R0Z4;
            ELSE
              Z7 := ZR0Z4;
            END_IF;
            Z4 := VMSTRINDEX + Z3 + 4;
            D0Z4 := Z7;
          END_FOR;
        END_IF;
        (* 桁が奇数なら最後のワードの下位バイトは桁の外。0 にして中身に混ぜない *)
        (* 残すと同じ中身どうしの == がワード単位の比較で外れる *)
        VMSTRLIMIT := VMSTRTEMP / 2;
        VMSTRFLAG := VMSTRLIMIT * 2;
        IF VMSTRTEMP <> VMSTRFLAG THEN
          Z4 := VMSTRLIMIT + Z3 + 4;
          Z7 := D0Z4;
          VMDISPATCH := Z7 / 256;
          Z7 := Z7 - VMDISPATCH * 256;
          IF Z7 < 0 THEN
            VMDISPATCH := VMDISPATCH - 1;
          END_IF;
          IF VMDISPATCH < 0 THEN
            VMDISPATCH := VMDISPATCH + 256;
          END_IF;
          Z7 := VMDISPATCH;
          D0Z4 := Z7 * 256;
        END_IF;
        VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(VMW3677);   (* スロット番号 *)
        VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 7;
        (* 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない *)
        IF VMW3677 = VMARRAYSP THEN
          VMARRAYSP := VMARRAYSP + 1;
        END_IF;
      END_IF;

    ELSIF VMCURRENTOPCODE = 22 THEN
      (* OP_SETGV (BB): global[symbols[b]] = R[a] *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMEXT2 := 0;
      (* シンボル表参照 (4ワード/エントリ) *)
      Z3 := VMOPERANDB * 4 + VMCURSYMBOLS;
      Z4 := Z3 + 1;
      Z5 := ZR0Z3;
      Z6 := ZR0Z4;
      Z7 := Z3 + 2;
      Z8 := ZR0Z7;
      Z7 := Z3 + 3;
      Z1 := ZR0Z7;   (* シンボル種別 *)
      (* レジスタアドレス *)
      IF Z1 = 5 THEN
        (* 汎用グローバルは値スロット。型タグごと写す *)
        Z3 := Z6;
        VMSLOT[(Z3 - 4000) / 4].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM;
        VMSLOT[(Z3 - 4000) / 4].SLTAG := VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG;
      ELSIF Z1 = 7 THEN
        (* インスタンス変数はレシーバの中。self のスロットの Z5 番目 *)
        Z3 := (VMSLOTW[VMREGSLOT + 0].SLW0 - 1) * 52 + 6012 + 4;
        Z3 := Z3 + Z5 * 4;
        VMSLOT[(Z3 - 4000) / 4].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM;
        VMSLOT[(Z3 - 4000) / 4].SLTAG := VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG;
      ELSIF Z1 = 1 THEN
        (* デバイス族そのものへの代入 ($DM = 1) は意味を持たない *)
        VMSTATUS := 3;
        VMERROR := 22;
        EXIT;
      ELSIF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 7 THEN
        (* 文字列を書けるのは D / W / R / ZR だけ *)
        (* **この検査は FOR の外に置く。** 中の BREAK は FOR を抜けるだけで *)
        (* 命令ループから出られず、エラーを書いてもそのまま走り続ける *)
        IF Z5 > 3 THEN
          VMSTATUS := 3;
          VMERROR := 22;
          EXIT;
        END_IF;
        (* 桁数。0 なら終端付き *)
        Z7 := Z8 / 16;
        (* 文字列スロットの見出し *)
        Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
        Z4 := Z4 * 52 + 6012;
        VMTEMP32BL := INT_TO_DINT(D0Z4);   (* バイト数 *)
        (* 書く長さと埋めるバイトを決める *)
        IF Z7 = 0 THEN
          (* 終端付き。バイト列 + 0 *)
          VMTEMP32L := VMTEMP32BL + 1;
          Z8 := 0;
        ELSE
          (* 固定長。余りは FARUBY_STR_FILL *)
          VMTEMP32L := INT_TO_DINT(Z7);
          Z8 := VMSTRFILL;
        END_IF;
        (* 中身の長さ。桁からはみ出す分は切り詰める *)
        IF VMTEMP32BL > VMTEMP32L THEN
          VMTEMP32BL := VMTEMP32L;
        END_IF;
        (* ワード数。奇数バイトなら最後のワードの下位バイトは埋めるバイト *)
        Z2 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L)) + 1;
        Z2 := Z2 / 2;
        IF Z2 > 0 THEN
          Z2 := Z2 - 1;
          FOR Z3 := 0 TO Z2 DO
            Z1 := Z3 * 2;   (* 先頭バイトの位置 *)
            Z7 := Z1 + 1;
            IF INT_TO_DINT(Z7) < VMTEMP32BL THEN
              (* 2 バイトとも中身。並びが同じなのでそのまま写す *)
              Z7 := Z3 + Z4 + 4;
              Z7 := D0Z7;
            ELSE
              (* 末尾の半端なワード。バイトごとに決める *)
              Z7 := 0;
              IF INT_TO_DINT(Z1) < VMTEMP32BL THEN
                Z7 := Z3 + Z4 + 4;
                Z7 := D0Z7;
                (* 上位バイトだけ中身 *)
                VMDISPATCH := Z7 / 256;
                Z7 := Z7 - VMDISPATCH * 256;
                IF Z7 < 0 THEN
                  VMDISPATCH := VMDISPATCH - 1;
                END_IF;
                IF VMDISPATCH < 0 THEN
                  VMDISPATCH := VMDISPATCH + 256;
                END_IF;
                Z7 := VMDISPATCH;
              ELSE
                IF INT_TO_DINT(Z1) < VMTEMP32L THEN
                  Z7 := Z8;
                END_IF;
              END_IF;
              Z7 := Z7 * 256;
              Z1 := Z1 + 1;
              IF INT_TO_DINT(Z1) < VMTEMP32L THEN
                Z7 := Z7 + Z8;
              END_IF;
            END_IF;
            (* ワードデバイスへ 1 ワード。種別は FOR に入る前に検査済み *)
            Z1 := Z3 + Z6;
            IF Z5 = 0 THEN
              D0Z1 := Z7;
            ELSIF Z5 = 1 THEN
              W0Z1 := Z7;
            ELSIF Z5 = 2 THEN
              R0Z1 := Z7;
            ELSE
              ZR0Z1 := Z7;
            END_IF;
          END_FOR;
        END_IF;
      ELSIF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 8 THEN
        (* **検査はすべて FOR の外に置く。** 中の BREAK は FOR を抜けるだけで *)
        (* 命令ループから出られず、エラーを書いてもそのまま走り続ける *)
        (* 個別ビットには書けない。1 要素が何ビットか決まらない *)
        IF Z8 = 5 THEN
          VMSTATUS := 3;
          VMERROR := 22;
          EXIT;
        END_IF;
        (* 生成コードが知っている種別か。知らない種別は FOR に入る前に弾く *)
        VMSTRCOUNT := 0;
        IF Z5 = 0 THEN
          VMSTRCOUNT := 1;
        END_IF;
        IF Z5 = 1 THEN
          VMSTRCOUNT := 1;
        END_IF;
        IF Z5 = 2 THEN
          VMSTRCOUNT := 1;
        END_IF;
        IF Z5 = 3 THEN
          VMSTRCOUNT := 1;
        END_IF;
        IF Z5 = 4 THEN
          VMSTRCOUNT := 1;
        END_IF;
        IF Z5 = 5 THEN
          VMSTRCOUNT := 1;
        END_IF;
        IF Z5 = 6 THEN
          VMSTRCOUNT := 1;
        END_IF;
        IF Z5 = 7 THEN
          VMSTRCOUNT := 1;
        END_IF;
        IF Z5 = 8 THEN
          VMSTRCOUNT := 1;
        END_IF;
        IF VMSTRCOUNT = 0 THEN
          VMSTATUS := 3;
          VMERROR := 22;
          EXIT;
        END_IF;
        (* 刻み。幅のワード数、ビットデバイスならその 16 倍 *)
        VMSTRLIMIT := 1;
        IF Z8 = 2 THEN
          VMSTRLIMIT := 2;
        END_IF;
        IF Z8 = 3 THEN
          VMSTRLIMIT := 2;
        END_IF;
        IF Z8 = 4 THEN
          VMSTRLIMIT := 2;
        END_IF;
        IF Z5 > 3 THEN
          VMSTRLIMIT := VMSTRLIMIT * 16;
        END_IF;
        (* スロットの見出しと書き先の先頭。どちらもループの中で動かさない *)
        Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
        Z4 := Z4 * 52 + 6012;
        VMSTRTEMP := Z6;   (* 書き先の先頭 *)
        VMTEMP32BL := INT_TO_DINT(D0Z4);   (* 要素数 *)
        (* 数値でない要素があった印。FOR を出てから判定する *)
        VMSTRFLAG := 0;
        IF VMTEMP32BL > 0 THEN
          Z7 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
          Z7 := Z7 - 1;
          FOR VMSTRINDEX := 0 TO Z7 DO
            Z3 := VMSTRINDEX * 4 + Z4 + 4;
            VMSTRCOUNT := 0;
            IF (VMSLOT[(Z3 - 4000) / 4].SLTAG >= 4) AND (VMSLOT[(Z3 - 4000) / 4].SLTAG <= 5) THEN
              VMSTRCOUNT := 1;
            END_IF;
            IF VMSTRCOUNT = 0 THEN
              VMSTRFLAG := 1;
            ELSE
              Z6 := VMSTRINDEX * VMSTRLIMIT + VMSTRTEMP;
              (* レジスタの値を書き込み先の幅に合わせて変換する *)
              (* 使う側の形だけを作る。Infinity や NaN の整数変換は *)
              (* 浮動小数点フォーマット異常になるため、.F 書き込みでは行わない *)
              IF Z8 = 4 THEN
                IF VMSLOT[(Z3 - 4000) / 4].SLTAG = 5 THEN
                  VMTEMP32BF := VMSLOTF[(Z3 - 4000) / 4].SLNUM;
                ELSE
                  VMTEMP32BF := DINT_TO_REAL(VMSLOT[(Z3 - 4000) / 4].SLNUM);   (* 整数→実数 *)
                END_IF;
              ELSE
                IF VMSLOT[(Z3 - 4000) / 4].SLTAG = 5 THEN
                  VMTEMP32L := REAL_TO_DINT(VMSLOTF[(Z3 - 4000) / 4].SLNUM);   (* 実数→整数 (0方向へ切り捨て) *)
                  (* この機種の実数→整数は四捨五入。0 方向へ 1 だけ戻す *)
                  IF VMSLOTF[(Z3 - 4000) / 4].SLNUM >= 0.0 THEN
                    IF DINT_TO_REAL(VMTEMP32L) > VMSLOTF[(Z3 - 4000) / 4].SLNUM THEN
                      VMTEMP32L := VMTEMP32L - 1;
                    END_IF;
                  ELSE
                    IF DINT_TO_REAL(VMTEMP32L) < VMSLOTF[(Z3 - 4000) / 4].SLNUM THEN
                      VMTEMP32L := VMTEMP32L + 1;
                    END_IF;
                  END_IF;
                ELSE
                  VMTEMP32L := VMSLOT[(Z3 - 4000) / 4].SLNUM;
                END_IF;
              END_IF;
              (* デバイスタイプ別書き込み *)
              (* ワードデバイス (EM, DM, ZF): Z8 (access_type) で幅を選ぶ *)
              (*   2=.L(32bit符号付き) *)
              (*   1=.U(16bit符号なし) *)
              (*   3=.D(32bit符号なし) *)
              (*   4=.F(実数) *)
              (*   それ以外=.S(16bit符号付き/既定) *)
              (* ビットデバイス (M, L, B, X, Y): 非0→ON, 0→OFF *)
              (*   true=1 / false=nil=0 なので値だけで判定できる *)
              IF Z5 = 0 THEN
                IF Z8 = 2 THEN
                  D0Z6 := VMTEMP32;
                  D1Z6 := VMTEMP32HI;
                ELSIF Z8 = 1 THEN
                  D0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                ELSIF Z8 = 3 THEN
                  D0Z6 := VMTEMP32;
                  D1Z6 := VMTEMP32HI;
                ELSIF Z8 = 4 THEN
                  D0Z6 := VMTEMP32B;
                  D1Z6 := VMTEMP32BHI;
                ELSE
                  D0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                END_IF;
              ELSIF Z5 = 1 THEN
                IF Z8 = 2 THEN
                  W0Z6 := VMTEMP32;
                  W1Z6 := VMTEMP32HI;
                ELSIF Z8 = 1 THEN
                  W0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                ELSIF Z8 = 3 THEN
                  W0Z6 := VMTEMP32;
                  W1Z6 := VMTEMP32HI;
                ELSIF Z8 = 4 THEN
                  W0Z6 := VMTEMP32B;
                  W1Z6 := VMTEMP32BHI;
                ELSE
                  W0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                END_IF;
              ELSIF Z5 = 2 THEN
                IF Z8 = 2 THEN
                  R0Z6 := VMTEMP32;
                  R1Z6 := VMTEMP32HI;
                ELSIF Z8 = 1 THEN
                  R0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                ELSIF Z8 = 3 THEN
                  R0Z6 := VMTEMP32;
                  R1Z6 := VMTEMP32HI;
                ELSIF Z8 = 4 THEN
                  R0Z6 := VMTEMP32B;
                  R1Z6 := VMTEMP32BHI;
                ELSE
                  R0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                END_IF;
              ELSIF Z5 = 3 THEN
                IF Z8 = 2 THEN
                  ZR0Z6 := VMTEMP32;
                  ZR1Z6 := VMTEMP32HI;
                ELSIF Z8 = 1 THEN
                  ZR0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                ELSIF Z8 = 3 THEN
                  ZR0Z6 := VMTEMP32;
                  ZR1Z6 := VMTEMP32HI;
                ELSIF Z8 = 4 THEN
                  ZR0Z6 := VMTEMP32B;
                  ZR1Z6 := VMTEMP32BHI;
                ELSE
                  ZR0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                END_IF;
              ELSIF Z5 = 4 THEN
                IF Z8 = 5 THEN
                  IF VMTEMP32L <> 0 THEN
                    M0Z6 := TRUE;
                  ELSE
                    M0Z6 := FALSE;
                  END_IF;
                ELSE
                  IF Z8 = 2 THEN
                    K8M0Z6 := VMTEMP32L;
                  ELSIF Z8 = 1 THEN
                    K4M0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  ELSIF Z8 = 3 THEN
                    K8M0Z6 := VMTEMP32L;
                  ELSIF Z8 = 4 THEN
                    K8M0Z6 := VMTEMP32BL;
                  ELSE
                    K4M0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  END_IF;
                END_IF;
              ELSIF Z5 = 5 THEN
                IF Z8 = 5 THEN
                  IF VMTEMP32L <> 0 THEN
                    L0Z6 := TRUE;
                  ELSE
                    L0Z6 := FALSE;
                  END_IF;
                ELSE
                  IF Z8 = 2 THEN
                    K8L0Z6 := VMTEMP32L;
                  ELSIF Z8 = 1 THEN
                    K4L0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  ELSIF Z8 = 3 THEN
                    K8L0Z6 := VMTEMP32L;
                  ELSIF Z8 = 4 THEN
                    K8L0Z6 := VMTEMP32BL;
                  ELSE
                    K4L0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  END_IF;
                END_IF;
              ELSIF Z5 = 6 THEN
                IF Z8 = 5 THEN
                  IF VMTEMP32L <> 0 THEN
                    B0Z6 := TRUE;
                  ELSE
                    B0Z6 := FALSE;
                  END_IF;
                ELSE
                  IF Z8 = 2 THEN
                    K8B0Z6 := VMTEMP32L;
                  ELSIF Z8 = 1 THEN
                    K4B0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  ELSIF Z8 = 3 THEN
                    K8B0Z6 := VMTEMP32L;
                  ELSIF Z8 = 4 THEN
                    K8B0Z6 := VMTEMP32BL;
                  ELSE
                    K4B0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  END_IF;
                END_IF;
              ELSIF Z5 = 7 THEN
                IF Z8 = 5 THEN
                  IF VMTEMP32L <> 0 THEN
                    X0Z6 := TRUE;
                  ELSE
                    X0Z6 := FALSE;
                  END_IF;
                ELSE
                  IF Z8 = 2 THEN
                    K8X0Z6 := VMTEMP32L;
                  ELSIF Z8 = 1 THEN
                    K4X0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  ELSIF Z8 = 3 THEN
                    K8X0Z6 := VMTEMP32L;
                  ELSIF Z8 = 4 THEN
                    K8X0Z6 := VMTEMP32BL;
                  ELSE
                    K4X0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  END_IF;
                END_IF;
              ELSIF Z5 = 8 THEN
                IF Z8 = 5 THEN
                  IF VMTEMP32L <> 0 THEN
                    Y0Z6 := TRUE;
                  ELSE
                    Y0Z6 := FALSE;
                  END_IF;
                ELSE
                  IF Z8 = 2 THEN
                    K8Y0Z6 := VMTEMP32L;
                  ELSIF Z8 = 1 THEN
                    K4Y0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  ELSIF Z8 = 3 THEN
                    K8Y0Z6 := VMTEMP32L;
                  ELSIF Z8 = 4 THEN
                    K8Y0Z6 := VMTEMP32BL;
                  ELSE
                    K4Y0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  END_IF;
                END_IF;
              ELSE
                (* 呼ぶ側が種別を確かめている。ここへは来ない *)
                VMDISPATCH := 0;
              END_IF;
            END_IF;
          END_FOR;
        END_IF;
        IF VMSTRFLAG = 1 THEN
          (* 数値でない要素があった。入れ子の書き出し方は決めていない *)
          VMSTATUS := 3;
          VMERROR := 22;
          EXIT;
        END_IF;
      ELSIF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 9 THEN
        (* ハッシュはデバイスへ写せない。鍵の並べ方が決まらない *)
        VMSTATUS := 3;
        VMERROR := 22;
        EXIT;
      ELSE
        IF Z8 >= 6 THEN
          (* 文字列の桁 (T) に文字列以外を書こうとした *)
          VMSTATUS := 3;
          VMERROR := 22;
          EXIT;
        END_IF;
        (* レジスタの値を書き込み先の幅に合わせて変換する *)
        (* 使う側の形だけを作る。Infinity や NaN の整数変換は *)
        (* 浮動小数点フォーマット異常になるため、.F 書き込みでは行わない *)
        IF Z8 = 4 THEN
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 5 THEN
            VMTEMP32BF := VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM;
          ELSE
            VMTEMP32BF := DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM);   (* 整数→実数 *)
          END_IF;
        ELSE
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 5 THEN
            VMTEMP32L := REAL_TO_DINT(VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM);   (* 実数→整数 (0方向へ切り捨て) *)
            (* この機種の実数→整数は四捨五入。0 方向へ 1 だけ戻す *)
            IF VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM >= 0.0 THEN
              IF DINT_TO_REAL(VMTEMP32L) > VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM THEN
                VMTEMP32L := VMTEMP32L - 1;
              END_IF;
            ELSE
              IF DINT_TO_REAL(VMTEMP32L) < VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM THEN
                VMTEMP32L := VMTEMP32L + 1;
              END_IF;
            END_IF;
          ELSE
            VMTEMP32L := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM;
          END_IF;
        END_IF;
        (* デバイスタイプ別書き込み *)
        (* ワードデバイス (EM, DM, ZF): Z8 (access_type) で幅を選ぶ *)
        (*   2=.L(32bit符号付き) *)
        (*   1=.U(16bit符号なし) *)
        (*   3=.D(32bit符号なし) *)
        (*   4=.F(実数) *)
        (*   それ以外=.S(16bit符号付き/既定) *)
        (* ビットデバイス (M, L, B, X, Y): 非0→ON, 0→OFF *)
        (*   true=1 / false=nil=0 なので値だけで判定できる *)
        IF Z5 = 0 THEN
          IF Z8 = 2 THEN
            D0Z6 := VMTEMP32;
            D1Z6 := VMTEMP32HI;
          ELSIF Z8 = 1 THEN
            D0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
          ELSIF Z8 = 3 THEN
            D0Z6 := VMTEMP32;
            D1Z6 := VMTEMP32HI;
          ELSIF Z8 = 4 THEN
            D0Z6 := VMTEMP32B;
            D1Z6 := VMTEMP32BHI;
          ELSE
            D0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
          END_IF;
        ELSIF Z5 = 1 THEN
          IF Z8 = 2 THEN
            W0Z6 := VMTEMP32;
            W1Z6 := VMTEMP32HI;
          ELSIF Z8 = 1 THEN
            W0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
          ELSIF Z8 = 3 THEN
            W0Z6 := VMTEMP32;
            W1Z6 := VMTEMP32HI;
          ELSIF Z8 = 4 THEN
            W0Z6 := VMTEMP32B;
            W1Z6 := VMTEMP32BHI;
          ELSE
            W0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
          END_IF;
        ELSIF Z5 = 2 THEN
          IF Z8 = 2 THEN
            R0Z6 := VMTEMP32;
            R1Z6 := VMTEMP32HI;
          ELSIF Z8 = 1 THEN
            R0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
          ELSIF Z8 = 3 THEN
            R0Z6 := VMTEMP32;
            R1Z6 := VMTEMP32HI;
          ELSIF Z8 = 4 THEN
            R0Z6 := VMTEMP32B;
            R1Z6 := VMTEMP32BHI;
          ELSE
            R0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
          END_IF;
        ELSIF Z5 = 3 THEN
          IF Z8 = 2 THEN
            ZR0Z6 := VMTEMP32;
            ZR1Z6 := VMTEMP32HI;
          ELSIF Z8 = 1 THEN
            ZR0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
          ELSIF Z8 = 3 THEN
            ZR0Z6 := VMTEMP32;
            ZR1Z6 := VMTEMP32HI;
          ELSIF Z8 = 4 THEN
            ZR0Z6 := VMTEMP32B;
            ZR1Z6 := VMTEMP32BHI;
          ELSE
            ZR0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
          END_IF;
        ELSIF Z5 = 4 THEN
          IF Z8 = 5 THEN
            IF VMTEMP32L <> 0 THEN
              M0Z6 := TRUE;
            ELSE
              M0Z6 := FALSE;
            END_IF;
          ELSE
            IF Z8 = 2 THEN
              K8M0Z6 := VMTEMP32L;
            ELSIF Z8 = 1 THEN
              K4M0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            ELSIF Z8 = 3 THEN
              K8M0Z6 := VMTEMP32L;
            ELSIF Z8 = 4 THEN
              K8M0Z6 := VMTEMP32BL;
            ELSE
              K4M0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            END_IF;
          END_IF;
        ELSIF Z5 = 5 THEN
          IF Z8 = 5 THEN
            IF VMTEMP32L <> 0 THEN
              L0Z6 := TRUE;
            ELSE
              L0Z6 := FALSE;
            END_IF;
          ELSE
            IF Z8 = 2 THEN
              K8L0Z6 := VMTEMP32L;
            ELSIF Z8 = 1 THEN
              K4L0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            ELSIF Z8 = 3 THEN
              K8L0Z6 := VMTEMP32L;
            ELSIF Z8 = 4 THEN
              K8L0Z6 := VMTEMP32BL;
            ELSE
              K4L0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            END_IF;
          END_IF;
        ELSIF Z5 = 6 THEN
          IF Z8 = 5 THEN
            IF VMTEMP32L <> 0 THEN
              B0Z6 := TRUE;
            ELSE
              B0Z6 := FALSE;
            END_IF;
          ELSE
            IF Z8 = 2 THEN
              K8B0Z6 := VMTEMP32L;
            ELSIF Z8 = 1 THEN
              K4B0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            ELSIF Z8 = 3 THEN
              K8B0Z6 := VMTEMP32L;
            ELSIF Z8 = 4 THEN
              K8B0Z6 := VMTEMP32BL;
            ELSE
              K4B0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            END_IF;
          END_IF;
        ELSIF Z5 = 7 THEN
          IF Z8 = 5 THEN
            IF VMTEMP32L <> 0 THEN
              X0Z6 := TRUE;
            ELSE
              X0Z6 := FALSE;
            END_IF;
          ELSE
            IF Z8 = 2 THEN
              K8X0Z6 := VMTEMP32L;
            ELSIF Z8 = 1 THEN
              K4X0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            ELSIF Z8 = 3 THEN
              K8X0Z6 := VMTEMP32L;
            ELSIF Z8 = 4 THEN
              K8X0Z6 := VMTEMP32BL;
            ELSE
              K4X0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            END_IF;
          END_IF;
        ELSIF Z5 = 8 THEN
          IF Z8 = 5 THEN
            IF VMTEMP32L <> 0 THEN
              Y0Z6 := TRUE;
            ELSE
              Y0Z6 := FALSE;
            END_IF;
          ELSE
            IF Z8 = 2 THEN
              K8Y0Z6 := VMTEMP32L;
            ELSIF Z8 = 1 THEN
              K4Y0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            ELSIF Z8 = 3 THEN
              K8Y0Z6 := VMTEMP32L;
            ELSIF Z8 = 4 THEN
              K8Y0Z6 := VMTEMP32BL;
            ELSE
              K4Y0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            END_IF;
          END_IF;
        ELSE
          VMSTATUS := 3;
          VMERROR := 22;
          EXIT;
        END_IF;
      END_IF;

    ELSE
      (* 未知のオペコード: エラー *)
      VMSTATUS := 3;
      VMERROR := VMCURRENTOPCODE;
      EXIT;

    END_IF;
  ELSIF VMCURRENTOPCODE <= 39 THEN
    (* オペコード 0x1D - 0x27 *)
    IF VMCURRENTOPCODE = 29 THEN
      (* OP_GETCONST (BB): R[a] = 定数 symbols[b] (クラス名か利用者の定数) *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMEXT2 := 0;
      (* シンボル表参照 (4ワード/エントリ) *)
      Z3 := VMOPERANDB * 4 + VMCURSYMBOLS;
      Z4 := Z3 + 1;
      Z5 := ZR0Z3;
      Z6 := ZR0Z4;
      Z7 := Z3 + 2;
      Z8 := ZR0Z7;
      Z7 := Z3 + 3;
      Z1 := ZR0Z7;   (* シンボル種別 *)
      IF Z1 = 6 THEN
        (* クラス名。実行時に作らないので番号を置くだけ *)
        VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(Z5);   (* クラス番号 *)
        VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 13;
      ELSE
        IF Z1 = 8 THEN
          (* 組み込みクラス (Array / Hash)。番号を置くだけ *)
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(Z5);   (* 組み込みクラス番号 *)
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 14;
        ELSE
          IF Z1 = 5 THEN
            (* 定数は値スロット。型タグごと写す *)
            Z3 := Z6;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[(Z3 - 4000) / 4].SLNUM;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := VMSLOT[(Z3 - 4000) / 4].SLTAG;
          ELSE
            (* クラスでも定数でもないシンボルを定数として読もうとした *)
            VMSTATUS := 3;
            VMERROR := 3;
            EXIT;
          END_IF;
        END_IF;
      END_IF;

    ELSIF VMCURRENTOPCODE = 30 THEN
      (* OP_SETCONST (BB): 定数 symbols[b] = R[a] (設定なら VM 状態へ) *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMEXT2 := 0;
      (* シンボル表参照 (4ワード/エントリ) *)
      Z3 := VMOPERANDB * 4 + VMCURSYMBOLS;
      Z4 := Z3 + 1;
      Z5 := ZR0Z3;
      Z6 := ZR0Z4;
      Z7 := Z3 + 2;
      Z8 := ZR0Z7;
      Z7 := Z3 + 3;
      Z1 := ZR0Z7;   (* シンボル種別 *)
      IF Z1 = 3 THEN
        IF Z5 = 1 THEN
          (* 固定長でデバイスへ書いたときの余りを埋めるバイト *)
          VMSTRFILL := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
        END_IF;
      ELSE
        IF Z1 = 5 THEN
          (* 利用者の定数は値スロット。型タグごと写す *)
          Z3 := Z6;
          VMSLOT[(Z3 - 4000) / 4].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM;
          VMSLOT[(Z3 - 4000) / 4].SLTAG := VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG;
        END_IF;
      END_IF;

    ELSIF VMCURRENTOPCODE = 33 THEN
      (* OP_GETUPVAR (BBB): R[a] = 外側 c 段の R[b] *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMOPERANDC := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      IF VMFRAMESP = 0 THEN
        (* トップレベルには外側が無い *)
        VMSTATUS := 3;
        VMERROR := 8;
        EXIT;
      END_IF;
      (* 定義元のフレームを c 段たどる *)
      Z3 := (VMFRAMESP - 1) * 10 + 396 + Z9;
      Z4 := D4Z3;
      VMTEMP32 := 0;   (* 鎖が尽きた印 *)
      IF VMOPERANDC > 0 THEN
        FOR Z5 := 1 TO VMOPERANDC DO
          IF Z4 = -1 THEN
            VMTEMP32 := 1;
          ELSE
            Z3 := Z4 * 10 + 396 + Z9;
            Z4 := D4Z3;
          END_IF;
        END_FOR;
      END_IF;
      IF VMTEMP32 <> 0 THEN
        (* 指定された段数だけ遡れなかった *)
        VMSTATUS := 3;
        VMERROR := 8;
        EXIT;
      END_IF;
      (* たどり着いたフレームのレジスタ窓。FRAME_NONE ならトップレベル *)
      Z6 := 76;
      IF Z4 <> -1 THEN
        Z3 := Z4 * 10 + 396 + Z9;
        Z6 := D3Z3;
      END_IF;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[(Z6) / 4 + VMOPERANDB].SLNUM;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := VMSLOT[(Z6) / 4 + VMOPERANDB].SLTAG;

    ELSIF VMCURRENTOPCODE = 34 THEN
      (* OP_SETUPVAR (BBB): 外側 c 段の R[b] = R[a] *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMOPERANDC := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      IF VMFRAMESP = 0 THEN
        (* トップレベルには外側が無い *)
        VMSTATUS := 3;
        VMERROR := 8;
        EXIT;
      END_IF;
      (* 定義元のフレームを c 段たどる *)
      Z3 := (VMFRAMESP - 1) * 10 + 396 + Z9;
      Z4 := D4Z3;
      VMTEMP32 := 0;   (* 鎖が尽きた印 *)
      IF VMOPERANDC > 0 THEN
        FOR Z5 := 1 TO VMOPERANDC DO
          IF Z4 = -1 THEN
            VMTEMP32 := 1;
          ELSE
            Z3 := Z4 * 10 + 396 + Z9;
            Z4 := D4Z3;
          END_IF;
        END_FOR;
      END_IF;
      IF VMTEMP32 <> 0 THEN
        (* 指定された段数だけ遡れなかった *)
        VMSTATUS := 3;
        VMERROR := 8;
        EXIT;
      END_IF;
      (* たどり着いたフレームのレジスタ窓。FRAME_NONE ならトップレベル *)
      Z6 := 76;
      IF Z4 <> -1 THEN
        Z3 := Z4 * 10 + 396 + Z9;
        Z6 := D3Z3;
      END_IF;
      VMSLOT[(Z6) / 4 + VMOPERANDB].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM;
      VMSLOT[(Z6) / 4 + VMOPERANDB].SLTAG := VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG;

    ELSIF VMCURRENTOPCODE = 35 THEN
      (* OP_GETIDX (B): R[a] = R[a][R[a+1]] (デバイス・配列・文字列) *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 11 THEN
        (* デバイス参照から種別・幅・アドレスを取り出す *)
        Z8 := VMSLOTW[VMREGSLOT + VMOPERANDA].SLW1 / 16;   (* アクセス幅 *)
        Z5 := VMSLOTW[VMREGSLOT + VMOPERANDA].SLW1 - Z8 * 16;   (* デバイス種別 *)
        (* アドレス = ベース + 添字。範囲外は黙って別の場所を読み書きしてしまうため弾く *)
        (* **上も下も同じエラーなので 1 つの条件で見ます** (`in_range`) *)
        VMTEMP32L := INT_TO_DINT(VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0) + VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM;
        IF (VMTEMP32L >= 0) AND (VMTEMP32L <= 65535) THEN
          Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
        ELSE
          VMSTATUS := 3;
          VMERROR := 2;
          EXIT;
        END_IF;
        IF Z8 >= 6 THEN
          (* 文字列を読めるのは D / W / R / ZR だけ *)
          (* **この検査は FOR の外に置く。** 中の BREAK は FOR を抜けるだけで *)
          (* 命令ループから出られず、エラーを書いてもそのまま走り続ける *)
          IF Z5 > 3 THEN
            VMSTATUS := 3;
            VMERROR := 2;
            EXIT;
          END_IF;
          VMSTRTEMP := Z8 / 16;   (* 桁数 = バイト数 *)
          IF VMSTRTEMP = 0 THEN
            (* 桁の無い T は読めない。長さが決まらない *)
            VMSTATUS := 3;
            VMERROR := 2;
            EXIT;
          END_IF;
          IF VMSTRTEMP > 96 THEN
            (* 1 スロットに収まらない桁数 *)
            VMSTATUS := 3;
            VMERROR := 10;
            EXIT;
          END_IF;
          (* プールの空きスロットを決める *)
          IF VMARRAYSP >= 32 THEN
            (* 順に渡すぶんは尽きた。前の走査が残した空き表から配る *)
            (* 空き表から配る。32 なら尽きた印 *)
            VMW3677 := 32;
            (* アドレスを載せる Z を 1 本借りる *)
            VMW3681 := Z6;
            (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
            IF VMW3687 < 32 THEN
              FOR VMW3676 := VMW3687 TO 31 DO
                (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                Z6 := VMW3676 * 52 + 6012;
                (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                  VMW3677 := VMW3676;
                END_IF;
              END_FOR;
            END_IF;
            (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
            VMW3687 := VMW3677 + 1;
            (* 借りた Z を返す *)
            Z6 := VMW3681;
            IF VMW3677 >= 32 THEN
              (* 空き表も尽きた。**ここで初めて走査する** *)
              (* --- 回収 (使い切ったときだけ走る) --- *)
              (* アドレスを載せる Z を 2 本借りる。確保の場所ごとに空きが違う *)
              VMW3681 := Z6;
              VMW3682 := Z7;
              (* 印と走査済みを消す *)
              FOR VMW3676 := 0 TO 31 DO
                Z6 := VMW3676 * 52 + 6012;
                D1Z6 := 0;
                D2Z6 := 0;
              END_FOR;
              (* ルート。レジスタ全 80 個と汎用グローバル 300 個 *)
              (* **窓ではなく物理的な全レジスタ。** 外側のフレームの値も生きている *)
              FOR VMW3676 := 0 TO 379 DO
                IF VMW3676 < 80 THEN
                  Z7 := VMW3676 * 4 + 4076;
                ELSE
                  Z7 := (VMW3676 - 80) * 4 + 4812;
                END_IF;
                VMW3678 := D0Z7;
                IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                  IF VMW3678 = 9 THEN
                    (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                    (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                    Z6 := (D1Z7) * 52 + 6012;
                    IF D1Z6 = 0 THEN
                      D1Z6 := 8;
                      VMW3680 := 1;
                    END_IF;
                    Z6 := (D2Z7) * 52 + 6012;
                    IF D1Z6 = 0 THEN
                      D1Z6 := 8;
                      VMW3680 := 1;
                    END_IF;
                  ELSIF VMW3678 = 10 THEN
                    (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                    IF D1Z7 > 0 THEN
                      Z6 := (D1Z7 - 1) * 52 + 6012;
                      IF D1Z6 = 0 THEN
                        D1Z6 := 10;
                        VMW3680 := 1;
                      END_IF;
                    END_IF;
                  ELSE
                    (* 文字列と配列。値がそのままスロット番号 *)
                    Z6 := (D1Z7) * 52 + 6012;
                    IF D1Z6 = 0 THEN
                      D1Z6 := VMW3678;
                      VMW3680 := 1;
                    END_IF;
                  END_IF;
                END_IF;
              END_FOR;
              (* 確保してレジスタへ書くまでのスロット。**まだどこからも届かない** *)
              (* 1 つの命令で 2 つ取るところ (ハッシュ) で要る。0 なら無し *)
              IF VMW3679 > 0 THEN
                Z6 := (VMW3679 - 1) * 52 + 6012;
                IF D1Z6 = 0 THEN
                  D1Z6 := 8;
                  VMW3680 := 1;
                END_IF;
              END_IF;
              (* 到達性を伝播する。印の付いたスロットの中身も辿る *)
              (* **印が増えなくなったら空回りします。** 最悪 32 周 *)
              (* **BREAK は使いません。** 命令ループの BREAK と違って内側の FOR を *)
              (* 抜けるだけですが、エラーの BREAK と見分けが付かなくなります *)
              (* ルート走査で印が付いているので 1 周は回す *)
              VMW3680 := 1;
              FOR VMW3683 := 0 TO 31 DO
                IF VMW3680 <> 0 THEN
                  VMW3680 := 0;
                  FOR VMW3676 := 0 TO 31 DO
                    Z6 := VMW3676 * 52 + 6012;
                    (* 見出しのアドレスを覚える。印を付けるときに Z6 が壊れる *)
                    VMW3684 := Z6;
                    VMW3678 := D1Z6;
                    IF VMW3678 <> 0 THEN
                      IF D2Z6 = 0 THEN
                        D2Z6 := 1;
                        (* 文字列の中身はバイト列。辿らない *)
                        IF VMW3678 <> 7 THEN
                          IF VMW3678 = 10 THEN
                            (* インスタンス変数は容量いっぱい使う *)
                            VMW3686 := 12;
                          ELSE
                            (* 配列は要素数まで *)
                            VMW3686 := D0Z6;
                          END_IF;
                          (* **要素数 0 では 1 つも見ない。** 書いていない要素を値スロットと *)
                          (* して読むと、前に入っていた文字列のバイト列が型タグに見え、 *)
                          (* プールの外へ印を書きに行くことがある *)
                          (* 符号なしなので 0 - 1 が 65535 になるのも同じ理由で避ける *)
                          IF VMW3686 > 0 THEN
                            VMW3686 := VMW3686 - 1;
                            (* 要素は値スロットの並び。ルートと同じ手で印を付ける *)
                            FOR VMW3685 := 0 TO VMW3686 DO
                              Z7 := VMW3684 + 4 + VMW3685 * 4;
                              VMW3678 := D0Z7;
                              IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                                IF VMW3678 = 9 THEN
                                  (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                                  (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                                  Z6 := (D1Z7) * 52 + 6012;
                                  IF D1Z6 = 0 THEN
                                    D1Z6 := 8;
                                    VMW3680 := 1;
                                  END_IF;
                                  Z6 := (D2Z7) * 52 + 6012;
                                  IF D1Z6 = 0 THEN
                                    D1Z6 := 8;
                                    VMW3680 := 1;
                                  END_IF;
                                ELSIF VMW3678 = 10 THEN
                                  (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                                  IF D1Z7 > 0 THEN
                                    Z6 := (D1Z7 - 1) * 52 + 6012;
                                    IF D1Z6 = 0 THEN
                                      D1Z6 := 10;
                                      VMW3680 := 1;
                                    END_IF;
                                  END_IF;
                                ELSE
                                  (* 文字列と配列。値がそのままスロット番号 *)
                                  Z6 := (D1Z7) * 52 + 6012;
                                  IF D1Z6 = 0 THEN
                                    D1Z6 := VMW3678;
                                    VMW3680 := 1;
                                  END_IF;
                                END_IF;
                              END_IF;
                            END_FOR;
                          END_IF;
                        END_IF;
                      END_IF;
                    END_IF;
                  END_FOR;
                END_IF;
              END_FOR;
              (* **印はここから空き表になる。** しおりを先頭へ戻す *)
              VMW3687 := 0;
              (* 借りた Z を返す *)
              Z6 := VMW3681;
              Z7 := VMW3682;
              (* 空き表から配る。32 なら尽きた印 *)
              VMW3677 := 32;
              (* アドレスを載せる Z を 1 本借りる *)
              VMW3681 := Z6;
              (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
              IF VMW3687 < 32 THEN
                FOR VMW3676 := VMW3687 TO 31 DO
                  (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                  Z6 := VMW3676 * 52 + 6012;
                  (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                  IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                    VMW3677 := VMW3676;
                  END_IF;
                END_FOR;
              END_IF;
              (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
              VMW3687 := VMW3677 + 1;
              (* 借りた Z を返す *)
              Z6 := VMW3681;
              IF VMW3677 >= 32 THEN
                (* 全スロットが生きている。回収しても足りない *)
                VMSTATUS := 3;
                VMERROR := 10;
                EXIT;
              END_IF;
            END_IF;
          ELSE
            (* まだ順に渡せる *)
            VMW3677 := VMARRAYSP;
          END_IF;
          Z3 := VMW3677 * 52 + 6012;
          D0Z3 := VMSTRTEMP;
          (* ワード単位で写す。並びが同じなので詰め替えは要らない *)
          VMSTRLIMIT := VMSTRTEMP + 1;
          VMSTRLIMIT := VMSTRLIMIT / 2;   (* ワード数 *)
          IF VMSTRLIMIT > 0 THEN
            VMSTRLIMIT := VMSTRLIMIT - 1;
            FOR VMSTRINDEX := 0 TO VMSTRLIMIT DO
              Z4 := VMSTRINDEX + Z6;   (* デバイスの位置 *)
              (* ワードデバイスから 1 ワード。種別は FOR に入る前に検査済み *)
              IF Z5 = 0 THEN
                Z7 := D0Z4;
              ELSIF Z5 = 1 THEN
                Z7 := W0Z4;
              ELSIF Z5 = 2 THEN
                Z7 := R0Z4;
              ELSE
                Z7 := ZR0Z4;
              END_IF;
              Z4 := VMSTRINDEX + Z3 + 4;
              D0Z4 := Z7;
            END_FOR;
          END_IF;
          (* 桁が奇数なら最後のワードの下位バイトは桁の外。0 にして中身に混ぜない *)
          (* 残すと同じ中身どうしの == がワード単位の比較で外れる *)
          VMSTRLIMIT := VMSTRTEMP / 2;
          VMSTRFLAG := VMSTRLIMIT * 2;
          IF VMSTRTEMP <> VMSTRFLAG THEN
            Z4 := VMSTRLIMIT + Z3 + 4;
            Z7 := D0Z4;
            VMDISPATCH := Z7 / 256;
            Z7 := Z7 - VMDISPATCH * 256;
            IF Z7 < 0 THEN
              VMDISPATCH := VMDISPATCH - 1;
            END_IF;
            IF VMDISPATCH < 0 THEN
              VMDISPATCH := VMDISPATCH + 256;
            END_IF;
            Z7 := VMDISPATCH;
            D0Z4 := Z7 * 256;
          END_IF;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(VMW3677);   (* スロット番号 *)
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 7;
          (* 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない *)
          IF VMW3677 = VMARRAYSP THEN
            VMARRAYSP := VMARRAYSP + 1;
          END_IF;
        ELSE
          (* デバイスタイプ別読み取り *)
          (* ワードデバイス (EM, DM, ZF): Z8 (access_type) で幅を選ぶ *)
          (*   2=.L(32bit符号付き) *)
          (*   1=.U(16bit符号なし) *)
          (*   3=.D(32bit符号なし) *)
          (*   4=.F(実数) *)
          (*   それ以外=.S(16bit符号付き/既定) *)
          (* ビットデバイス (M, L, B, X, Y): ON→true, OFF→false *)
          (*   整数の 1/0 ではなく真偽値。0 は Ruby では真なので、 *)
          (*   整数にすると if $MR10 が常に成立してしまう *)
          IF Z5 = 0 THEN
            IF Z8 = 2 THEN
              VMTEMP32 := D0Z6;
              VMTEMP32HI := D1Z6;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 1 THEN
              VMTEMP32L := INT_TO_DINT(D0Z6);
              IF VMTEMP32L < 0 THEN
                VMTEMP32L := VMTEMP32L + 65536;
              END_IF;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 3 THEN
              VMTEMP32 := D0Z6;
              VMTEMP32HI := D1Z6;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 4 THEN
              VMTEMP32 := D0Z6;
              VMTEMP32HI := D1Z6;
              VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32F;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
            ELSE
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(D0Z6);
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            END_IF;
          ELSIF Z5 = 1 THEN
            IF Z8 = 2 THEN
              VMTEMP32 := W0Z6;
              VMTEMP32HI := W1Z6;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 1 THEN
              VMTEMP32L := INT_TO_DINT(W0Z6);
              IF VMTEMP32L < 0 THEN
                VMTEMP32L := VMTEMP32L + 65536;
              END_IF;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 3 THEN
              VMTEMP32 := W0Z6;
              VMTEMP32HI := W1Z6;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 4 THEN
              VMTEMP32 := W0Z6;
              VMTEMP32HI := W1Z6;
              VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32F;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
            ELSE
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(W0Z6);
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            END_IF;
          ELSIF Z5 = 2 THEN
            IF Z8 = 2 THEN
              VMTEMP32 := R0Z6;
              VMTEMP32HI := R1Z6;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 1 THEN
              VMTEMP32L := INT_TO_DINT(R0Z6);
              IF VMTEMP32L < 0 THEN
                VMTEMP32L := VMTEMP32L + 65536;
              END_IF;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 3 THEN
              VMTEMP32 := R0Z6;
              VMTEMP32HI := R1Z6;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 4 THEN
              VMTEMP32 := R0Z6;
              VMTEMP32HI := R1Z6;
              VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32F;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
            ELSE
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(R0Z6);
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            END_IF;
          ELSIF Z5 = 3 THEN
            IF Z8 = 2 THEN
              VMTEMP32 := ZR0Z6;
              VMTEMP32HI := ZR1Z6;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 1 THEN
              VMTEMP32L := INT_TO_DINT(ZR0Z6);
              IF VMTEMP32L < 0 THEN
                VMTEMP32L := VMTEMP32L + 65536;
              END_IF;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 3 THEN
              VMTEMP32 := ZR0Z6;
              VMTEMP32HI := ZR1Z6;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            ELSIF Z8 = 4 THEN
              VMTEMP32 := ZR0Z6;
              VMTEMP32HI := ZR1Z6;
              VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32F;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
            ELSE
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(ZR0Z6);
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
            END_IF;
          ELSIF Z5 = 4 THEN
            IF Z8 = 5 THEN
              IF M0Z6 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
              ELSE
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
              END_IF;
            ELSE
              IF Z8 = 2 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := K8M0Z6;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
              ELSIF Z8 = 1 THEN
                VMTEMP32L := INT_TO_DINT(K4M0Z6);
                IF VMTEMP32L < 0 THEN
                  VMTEMP32L := VMTEMP32L + 65536;
                END_IF;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
              ELSIF Z8 = 3 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := K8M0Z6;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
              ELSIF Z8 = 4 THEN
                VMTEMP32L := K8M0Z6;
                VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32F;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
              ELSE
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(K4M0Z6);
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
              END_IF;
            END_IF;
          ELSIF Z5 = 5 THEN
            IF Z8 = 5 THEN
              IF L0Z6 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
              ELSE
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
              END_IF;
            ELSE
              IF Z8 = 2 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := K8L0Z6;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
              ELSIF Z8 = 1 THEN
                VMTEMP32L := INT_TO_DINT(K4L0Z6);
                IF VMTEMP32L < 0 THEN
                  VMTEMP32L := VMTEMP32L + 65536;
                END_IF;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
              ELSIF Z8 = 3 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := K8L0Z6;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
              ELSIF Z8 = 4 THEN
                VMTEMP32L := K8L0Z6;
                VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32F;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
              ELSE
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(K4L0Z6);
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
              END_IF;
            END_IF;
          ELSIF Z5 = 6 THEN
            IF Z8 = 5 THEN
              IF B0Z6 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
              ELSE
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
              END_IF;
            ELSE
              IF Z8 = 2 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := K8B0Z6;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
              ELSIF Z8 = 1 THEN
                VMTEMP32L := INT_TO_DINT(K4B0Z6);
                IF VMTEMP32L < 0 THEN
                  VMTEMP32L := VMTEMP32L + 65536;
                END_IF;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
              ELSIF Z8 = 3 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := K8B0Z6;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
              ELSIF Z8 = 4 THEN
                VMTEMP32L := K8B0Z6;
                VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32F;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
              ELSE
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(K4B0Z6);
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
              END_IF;
            END_IF;
          ELSIF Z5 = 7 THEN
            IF Z8 = 5 THEN
              IF X0Z6 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
              ELSE
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
              END_IF;
            ELSE
              IF Z8 = 2 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := K8X0Z6;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
              ELSIF Z8 = 1 THEN
                VMTEMP32L := INT_TO_DINT(K4X0Z6);
                IF VMTEMP32L < 0 THEN
                  VMTEMP32L := VMTEMP32L + 65536;
                END_IF;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
              ELSIF Z8 = 3 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := K8X0Z6;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
              ELSIF Z8 = 4 THEN
                VMTEMP32L := K8X0Z6;
                VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32F;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
              ELSE
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(K4X0Z6);
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
              END_IF;
            END_IF;
          ELSIF Z5 = 8 THEN
            IF Z8 = 5 THEN
              IF Y0Z6 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
              ELSE
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
              END_IF;
            ELSE
              IF Z8 = 2 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := K8Y0Z6;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
              ELSIF Z8 = 1 THEN
                VMTEMP32L := INT_TO_DINT(K4Y0Z6);
                IF VMTEMP32L < 0 THEN
                  VMTEMP32L := VMTEMP32L + 65536;
                END_IF;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
              ELSIF Z8 = 3 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := K8Y0Z6;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
              ELSIF Z8 = 4 THEN
                VMTEMP32L := K8Y0Z6;
                VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32F;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
              ELSE
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(K4Y0Z6);
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
              END_IF;
            END_IF;
          ELSE
            VMSTATUS := 3;
            VMERROR := 2;
            EXIT;
          END_IF;
        END_IF;
      ELSIF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 8 THEN
        (* スロットの見出し。R[a] を書き換える前に読む *)
        Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
        Z4 := Z4 * 52 + 6012;
        VMTEMP32BL := INT_TO_DINT(D0Z4);   (* 要素数 *)
        (* 負の添字は後ろから数える (Ruby の a[-1] は最後の要素) *)
        VMTEMP32L := VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM;
        IF VMTEMP32L < 0 THEN
          VMTEMP32L := VMTEMP32L + VMTEMP32BL;
        END_IF;
        (* 範囲外は nil (Ruby と同じ)。エラーにはしない *)
        IF VMTEMP32L < 0 THEN
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 1;
        ELSIF VMTEMP32L >= VMTEMP32BL THEN
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 1;
        ELSE
          Z5 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
          Z5 := Z5 * 4 + Z4 + 4;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[(Z5 - 4000) / 4].SLNUM;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := VMSLOT[(Z5 - 4000) / 4].SLTAG;
        END_IF;
      ELSIF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 9 THEN
        (* 鍵の配列の見出し。R[a] を書き換える前に読む *)
        Z4 := VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0;
        Z4 := Z4 * 52 + 6012;
        VMTEMP32BL := INT_TO_DINT(D0Z4);   (* 組の数 *)
        Z5 := VMSLOTW[VMREGSLOT + VMOPERANDA].SLW1;   (* 値の配列 *)
        Z5 := Z5 * 52 + 6012;
        (* 鍵を先頭から探す。一致は型と値の両方 (Ruby の eql? と同じ) *)
        VMTEMP32L := -1;
        IF VMTEMP32BL > 0 THEN
          Z8 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
          Z8 := Z8 - 1;
          FOR Z6 := 0 TO Z8 DO
            IF VMTEMP32L < 0 THEN
              (* 最初に一致したものを採る *)
              Z7 := Z6 * 4 + Z4 + 4;
              IF VMSLOT[(Z7 - 4000) / 4].SLTAG = VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG THEN
                IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 7 THEN
                  (* 文字列の鍵は中身で照合する。スロットが違っても同じ鍵 *)
                  (* 文字列は中身で比べる。スロット番号ではない *)
                  (* Z3 を借りる。返すまでの間に呼ぶ側の値を壊さないため *)
                  VMSTRSAVEDZ := Z3;
                  VMSTRFLAG := 0;
                  Z3 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[(Z7 - 4000) / 4].SLNUM));
                  Z3 := Z3 * 52 + 6012;
                  VMSTRTEMP := D0Z3;   (* バイト数 *)
                  Z3 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM));
                  Z3 := Z3 * 52 + 6012;
                  IF VMSTRTEMP = D0Z3 THEN
                    (* バイト数が同じ。ここから中身を見る *)
                    VMSTRFLAG := 1;
                    VMSTRLIMIT := VMSTRTEMP + 1;
                    VMSTRLIMIT := VMSTRLIMIT / 2;   (* ワード数 *)
                    IF VMSTRLIMIT > 0 THEN
                      VMSTRLIMIT := VMSTRLIMIT - 1;
                      FOR VMSTRINDEX := 0 TO VMSTRLIMIT DO
                        Z3 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[(Z7 - 4000) / 4].SLNUM));
                        Z3 := Z3 * 52 + 6012;
                        Z3 := VMSTRINDEX + Z3 + 4;
                        VMSTRTEMP := D0Z3;
                        Z3 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM));
                        Z3 := Z3 * 52 + 6012;
                        Z3 := VMSTRINDEX + Z3 + 4;
                        IF VMSTRTEMP <> D0Z3 THEN
                          VMSTRFLAG := 0;
                        END_IF;
                      END_FOR;
                    END_IF;
                  END_IF;
                  (* 借りた Z3 を返す *)
                  Z3 := VMSTRSAVEDZ;
                  IF VMSTRFLAG = 1 THEN
                    VMTEMP32L := INT_TO_DINT(Z6);
                  END_IF;
                ELSE
                  IF VMSLOT[(Z7 - 4000) / 4].SLNUM = VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
                    VMTEMP32L := INT_TO_DINT(Z6);
                  END_IF;
                END_IF;
              END_IF;
            END_IF;
          END_FOR;
        END_IF;
        IF VMTEMP32L < 0 THEN
          (* 無い鍵は nil (Ruby と同じ) *)
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 1;
        ELSE
          Z7 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
          Z7 := Z7 * 4 + Z5 + 4;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[(Z7 - 4000) / 4].SLNUM;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := VMSLOT[(Z7 - 4000) / 4].SLTAG;
        END_IF;
      ELSIF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 7 THEN
        Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
        Z4 := Z4 * 52 + 6012;
        VMTEMP32L := VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM;
        IF VMTEMP32L < 0 THEN
          (* 負の添字は後ろから数える。文字数が要るので一度なめる *)
          VMSTRTARGET := 32767;
          (* 文字の切れ目を先頭から数える。バイト列は 1 回だけなめる *)
          VMSTRLIMIT := D0Z4;   (* バイト数 *)
          VMSTRCOUNT := 0;
          VMSTRSKIP := 0;
          VMSTRFOUND := VMSTRLIMIT;   (* 見つからなければバイト数のまま *)
          VMSTRFOUNDEND := VMSTRLIMIT;
          IF VMSTRLIMIT > 0 THEN
            Z6 := VMSTRLIMIT;
            Z6 := Z6 - 1;
            FOR VMSTRINDEX := 0 TO Z6 DO
              Z8 := VMSTRINDEX / 2;
              Z7 := Z8 + Z4 + 4;
              Z7 := D0Z7;
              Z8 := Z7 / 256;
              Z7 := Z7 - Z8 * 256;
              IF Z7 < 0 THEN
                Z7 := Z7 + 256;
                Z8 := Z8 - 1;
              END_IF;
              IF Z8 < 0 THEN
                Z8 := Z8 + 256;
              END_IF;
              IF VMSTRINDEX - (VMSTRINDEX / 2) * 2 = 0 THEN
                Z7 := Z8;   (* 偶数の位置は上位バイト *)
              END_IF;
              (* この位置が文字の先頭かどうか *)
              VMSTRFLAG := 1;
              IF VMSTRENCODING = 0 THEN
                (* 継続バイト (10xxxxxx) は文字の途中 *)
                IF (Z7 >= 128) AND (Z7 < 192) THEN
                  VMSTRFLAG := 0;
                END_IF;
              ELSIF VMSTRENCODING = 1 THEN
                IF VMSTRSKIP = 1 THEN
                  (* 先導バイトの次は後続バイト *)
                  VMSTRFLAG := 0;
                  VMSTRSKIP := 0;
                ELSE
                  (* 先導バイト (0x81-0x9F, 0xE0-0xEF) なら次のバイトは後続 *)
                  IF (Z7 >= 129) AND (Z7 <= 159) THEN
                    VMSTRSKIP := 1;
                  END_IF;
                  IF (Z7 >= 224) AND (Z7 <= 239) THEN
                    VMSTRSKIP := 1;
                  END_IF;
                END_IF;
              END_IF;
              (* ASCII はどのバイトも文字の先頭なので何も見ない *)
              IF VMSTRFLAG = 1 THEN
                IF VMSTRTARGET <= 96 THEN
                  (* 探している文字なら位置を控える。次の切れ目がその文字の終わり *)
                  IF VMSTRCOUNT = VMSTRTARGET THEN
                    VMSTRFOUND := VMSTRINDEX;
                  END_IF;
                  Z7 := VMSTRTARGET + 1;
                  IF VMSTRCOUNT = Z7 THEN
                    VMSTRFOUNDEND := VMSTRINDEX;
                  END_IF;
                END_IF;
                VMSTRCOUNT := VMSTRCOUNT + 1;
              END_IF;
            END_FOR;
          END_IF;
          VMTEMP32L := VMTEMP32L + INT_TO_DINT(VMSTRCOUNT);
        END_IF;
        IF VMTEMP32L < 0 THEN
          (* 後ろから数えても先頭より前。範囲外は nil (Ruby と同じ) *)
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 1;
        ELSIF VMTEMP32L > 96 THEN
          (* 1 文字 1 バイト以上なので、バイト数を超える番号は必ず範囲外 *)
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 1;
        ELSE
          VMSTRTARGET := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
          (* 文字の切れ目を先頭から数える。バイト列は 1 回だけなめる *)
          VMSTRLIMIT := D0Z4;   (* バイト数 *)
          VMSTRCOUNT := 0;
          VMSTRSKIP := 0;
          VMSTRFOUND := VMSTRLIMIT;   (* 見つからなければバイト数のまま *)
          VMSTRFOUNDEND := VMSTRLIMIT;
          IF VMSTRLIMIT > 0 THEN
            Z6 := VMSTRLIMIT;
            Z6 := Z6 - 1;
            FOR VMSTRINDEX := 0 TO Z6 DO
              Z8 := VMSTRINDEX / 2;
              Z7 := Z8 + Z4 + 4;
              Z7 := D0Z7;
              Z8 := Z7 / 256;
              Z7 := Z7 - Z8 * 256;
              IF Z7 < 0 THEN
                Z7 := Z7 + 256;
                Z8 := Z8 - 1;
              END_IF;
              IF Z8 < 0 THEN
                Z8 := Z8 + 256;
              END_IF;
              IF VMSTRINDEX - (VMSTRINDEX / 2) * 2 = 0 THEN
                Z7 := Z8;   (* 偶数の位置は上位バイト *)
              END_IF;
              (* この位置が文字の先頭かどうか *)
              VMSTRFLAG := 1;
              IF VMSTRENCODING = 0 THEN
                (* 継続バイト (10xxxxxx) は文字の途中 *)
                IF (Z7 >= 128) AND (Z7 < 192) THEN
                  VMSTRFLAG := 0;
                END_IF;
              ELSIF VMSTRENCODING = 1 THEN
                IF VMSTRSKIP = 1 THEN
                  (* 先導バイトの次は後続バイト *)
                  VMSTRFLAG := 0;
                  VMSTRSKIP := 0;
                ELSE
                  (* 先導バイト (0x81-0x9F, 0xE0-0xEF) なら次のバイトは後続 *)
                  IF (Z7 >= 129) AND (Z7 <= 159) THEN
                    VMSTRSKIP := 1;
                  END_IF;
                  IF (Z7 >= 224) AND (Z7 <= 239) THEN
                    VMSTRSKIP := 1;
                  END_IF;
                END_IF;
              END_IF;
              (* ASCII はどのバイトも文字の先頭なので何も見ない *)
              IF VMSTRFLAG = 1 THEN
                IF VMSTRTARGET <= 96 THEN
                  (* 探している文字なら位置を控える。次の切れ目がその文字の終わり *)
                  IF VMSTRCOUNT = VMSTRTARGET THEN
                    VMSTRFOUND := VMSTRINDEX;
                  END_IF;
                  Z7 := VMSTRTARGET + 1;
                  IF VMSTRCOUNT = Z7 THEN
                    VMSTRFOUNDEND := VMSTRINDEX;
                  END_IF;
                END_IF;
                VMSTRCOUNT := VMSTRCOUNT + 1;
              END_IF;
            END_FOR;
          END_IF;
          IF VMSTRFOUND >= VMSTRLIMIT THEN
            (* そこまで文字が無い。範囲外は nil (Ruby と同じ) *)
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 1;
          ELSE
            (* プールの空きスロットを決める *)
            IF VMARRAYSP >= 32 THEN
              (* 順に渡すぶんは尽きた。前の走査が残した空き表から配る *)
              (* 空き表から配る。32 なら尽きた印 *)
              VMW3677 := 32;
              (* アドレスを載せる Z を 1 本借りる *)
              VMW3681 := Z6;
              (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
              IF VMW3687 < 32 THEN
                FOR VMW3676 := VMW3687 TO 31 DO
                  (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                  Z6 := VMW3676 * 52 + 6012;
                  (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                  IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                    VMW3677 := VMW3676;
                  END_IF;
                END_FOR;
              END_IF;
              (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
              VMW3687 := VMW3677 + 1;
              (* 借りた Z を返す *)
              Z6 := VMW3681;
              IF VMW3677 >= 32 THEN
                (* 空き表も尽きた。**ここで初めて走査する** *)
                (* --- 回収 (使い切ったときだけ走る) --- *)
                (* アドレスを載せる Z を 2 本借りる。確保の場所ごとに空きが違う *)
                VMW3681 := Z6;
                VMW3682 := Z7;
                (* 印と走査済みを消す *)
                FOR VMW3676 := 0 TO 31 DO
                  Z6 := VMW3676 * 52 + 6012;
                  D1Z6 := 0;
                  D2Z6 := 0;
                END_FOR;
                (* ルート。レジスタ全 80 個と汎用グローバル 300 個 *)
                (* **窓ではなく物理的な全レジスタ。** 外側のフレームの値も生きている *)
                FOR VMW3676 := 0 TO 379 DO
                  IF VMW3676 < 80 THEN
                    Z7 := VMW3676 * 4 + 4076;
                  ELSE
                    Z7 := (VMW3676 - 80) * 4 + 4812;
                  END_IF;
                  VMW3678 := D0Z7;
                  IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                    IF VMW3678 = 9 THEN
                      (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                      (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                      Z6 := (D1Z7) * 52 + 6012;
                      IF D1Z6 = 0 THEN
                        D1Z6 := 8;
                        VMW3680 := 1;
                      END_IF;
                      Z6 := (D2Z7) * 52 + 6012;
                      IF D1Z6 = 0 THEN
                        D1Z6 := 8;
                        VMW3680 := 1;
                      END_IF;
                    ELSIF VMW3678 = 10 THEN
                      (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                      IF D1Z7 > 0 THEN
                        Z6 := (D1Z7 - 1) * 52 + 6012;
                        IF D1Z6 = 0 THEN
                          D1Z6 := 10;
                          VMW3680 := 1;
                        END_IF;
                      END_IF;
                    ELSE
                      (* 文字列と配列。値がそのままスロット番号 *)
                      Z6 := (D1Z7) * 52 + 6012;
                      IF D1Z6 = 0 THEN
                        D1Z6 := VMW3678;
                        VMW3680 := 1;
                      END_IF;
                    END_IF;
                  END_IF;
                END_FOR;
                (* 確保してレジスタへ書くまでのスロット。**まだどこからも届かない** *)
                (* 1 つの命令で 2 つ取るところ (ハッシュ) で要る。0 なら無し *)
                IF VMW3679 > 0 THEN
                  Z6 := (VMW3679 - 1) * 52 + 6012;
                  IF D1Z6 = 0 THEN
                    D1Z6 := 8;
                    VMW3680 := 1;
                  END_IF;
                END_IF;
                (* 到達性を伝播する。印の付いたスロットの中身も辿る *)
                (* **印が増えなくなったら空回りします。** 最悪 32 周 *)
                (* **BREAK は使いません。** 命令ループの BREAK と違って内側の FOR を *)
                (* 抜けるだけですが、エラーの BREAK と見分けが付かなくなります *)
                (* ルート走査で印が付いているので 1 周は回す *)
                VMW3680 := 1;
                FOR VMW3683 := 0 TO 31 DO
                  IF VMW3680 <> 0 THEN
                    VMW3680 := 0;
                    FOR VMW3676 := 0 TO 31 DO
                      Z6 := VMW3676 * 52 + 6012;
                      (* 見出しのアドレスを覚える。印を付けるときに Z6 が壊れる *)
                      VMW3684 := Z6;
                      VMW3678 := D1Z6;
                      IF VMW3678 <> 0 THEN
                        IF D2Z6 = 0 THEN
                          D2Z6 := 1;
                          (* 文字列の中身はバイト列。辿らない *)
                          IF VMW3678 <> 7 THEN
                            IF VMW3678 = 10 THEN
                              (* インスタンス変数は容量いっぱい使う *)
                              VMW3686 := 12;
                            ELSE
                              (* 配列は要素数まで *)
                              VMW3686 := D0Z6;
                            END_IF;
                            (* **要素数 0 では 1 つも見ない。** 書いていない要素を値スロットと *)
                            (* して読むと、前に入っていた文字列のバイト列が型タグに見え、 *)
                            (* プールの外へ印を書きに行くことがある *)
                            (* 符号なしなので 0 - 1 が 65535 になるのも同じ理由で避ける *)
                            IF VMW3686 > 0 THEN
                              VMW3686 := VMW3686 - 1;
                              (* 要素は値スロットの並び。ルートと同じ手で印を付ける *)
                              FOR VMW3685 := 0 TO VMW3686 DO
                                Z7 := VMW3684 + 4 + VMW3685 * 4;
                                VMW3678 := D0Z7;
                                IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                                  IF VMW3678 = 9 THEN
                                    (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                                    (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                                    Z6 := (D1Z7) * 52 + 6012;
                                    IF D1Z6 = 0 THEN
                                      D1Z6 := 8;
                                      VMW3680 := 1;
                                    END_IF;
                                    Z6 := (D2Z7) * 52 + 6012;
                                    IF D1Z6 = 0 THEN
                                      D1Z6 := 8;
                                      VMW3680 := 1;
                                    END_IF;
                                  ELSIF VMW3678 = 10 THEN
                                    (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                                    IF D1Z7 > 0 THEN
                                      Z6 := (D1Z7 - 1) * 52 + 6012;
                                      IF D1Z6 = 0 THEN
                                        D1Z6 := 10;
                                        VMW3680 := 1;
                                      END_IF;
                                    END_IF;
                                  ELSE
                                    (* 文字列と配列。値がそのままスロット番号 *)
                                    Z6 := (D1Z7) * 52 + 6012;
                                    IF D1Z6 = 0 THEN
                                      D1Z6 := VMW3678;
                                      VMW3680 := 1;
                                    END_IF;
                                  END_IF;
                                END_IF;
                              END_FOR;
                            END_IF;
                          END_IF;
                        END_IF;
                      END_IF;
                    END_FOR;
                  END_IF;
                END_FOR;
                (* **印はここから空き表になる。** しおりを先頭へ戻す *)
                VMW3687 := 0;
                (* 借りた Z を返す *)
                Z6 := VMW3681;
                Z7 := VMW3682;
                (* 空き表から配る。32 なら尽きた印 *)
                VMW3677 := 32;
                (* アドレスを載せる Z を 1 本借りる *)
                VMW3681 := Z6;
                (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
                IF VMW3687 < 32 THEN
                  FOR VMW3676 := VMW3687 TO 31 DO
                    (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                    Z6 := VMW3676 * 52 + 6012;
                    (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                    IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                      VMW3677 := VMW3676;
                    END_IF;
                  END_FOR;
                END_IF;
                (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
                VMW3687 := VMW3677 + 1;
                (* 借りた Z を返す *)
                Z6 := VMW3681;
                IF VMW3677 >= 32 THEN
                  (* 全スロットが生きている。回収しても足りない *)
                  VMSTATUS := 3;
                  VMERROR := 10;
                  EXIT;
                END_IF;
              END_IF;
            ELSE
              (* まだ順に渡せる *)
              VMW3677 := VMARRAYSP;
            END_IF;
            Z3 := VMW3677;
            Z3 := Z3 * 52 + 6012;
            VMTEMP32L := 0;   (* 新しいスロットは空から始める *)
            VMTEMP32BL := INT_TO_DINT(VMSTRFOUNDEND) - INT_TO_DINT(VMSTRFOUND);   (* その文字のバイト数 *)
            IF VMTEMP32BL > 0 THEN
              Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
              Z6 := Z6 - 1;
              FOR Z5 := 0 TO Z6 DO
                (* 継ぎ足す元のバイトを 1 つ取り出す *)
                VMSTRSKIP := VMSTRFOUND + Z5;   (* 元の位置 *)
                Z7 := VMSTRSKIP / 2;
                Z8 := Z7 + Z4 + 4;
                Z8 := D0Z8;
                Z7 := Z7 * 2;
                IF VMSTRSKIP = Z7 THEN
                  (* 偶数の位置は上位バイト *)
                  VMDISPATCH := Z8 / 256;
                  Z8 := Z8 - VMDISPATCH * 256;
                  IF Z8 < 0 THEN
                    VMDISPATCH := VMDISPATCH - 1;
                  END_IF;
                  IF VMDISPATCH < 0 THEN
                    VMDISPATCH := VMDISPATCH + 256;
                  END_IF;
                  Z8 := VMDISPATCH;
                ELSE
                  (* 奇数の位置は下位バイト *)
                  Z7 := Z8 / 256;
                  Z8 := Z8 - Z7 * 256;
                  IF Z8 < 0 THEN
                    Z8 := Z8 + 256;
                  END_IF;
                END_IF;
                (* 書き先の位置 (継ぎ足す先の長さ + 何バイト目か) *)
                VMSTRTEMP := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L)) + Z5;
                Z7 := VMSTRTEMP;
                Z7 := Z7 / 2;
                Z7 := Z7 + Z3 + 4;
                VMSTRLIMIT := VMSTRTEMP / 2;
                VMSTRLIMIT := VMSTRLIMIT * 2;
                IF VMSTRTEMP = VMSTRLIMIT THEN
                  (* 偶数。下位バイトは 0 にしておく (次のバイトか詰め物が入る) *)
                  D0Z7 := Z8 * 256;
                ELSE
                  (* 奇数。上位バイトを残して下位に入れる *)
                  VMSTRLIMIT := D0Z7;
                  VMDISPATCH := VMSTRLIMIT / 256;
                  VMSTRLIMIT := VMSTRLIMIT - VMDISPATCH * 256;
                  IF VMSTRLIMIT < 0 THEN
                    VMDISPATCH := VMDISPATCH - 1;
                  END_IF;
                  IF VMDISPATCH < 0 THEN
                    VMDISPATCH := VMDISPATCH + 256;
                  END_IF;
                  VMSTRLIMIT := VMDISPATCH;
                  D0Z7 := VMSTRLIMIT * 256 + Z8;
                END_IF;
              END_FOR;
            END_IF;
            (* 長さを更新する *)
            VMTEMP32L := VMTEMP32L + VMTEMP32BL;
            D0Z3 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(VMW3677);   (* スロット番号 *)
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 7;
            (* 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない *)
            IF VMW3677 = VMARRAYSP THEN
              VMARRAYSP := VMARRAYSP + 1;
            END_IF;
          END_IF;
        END_IF;
      ELSIF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 4 THEN
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG <> 4 THEN
          VMSTATUS := 3;
          VMERROR := 2;
          EXIT;
        END_IF;
        (* 整数のビットを 1 つ取る (Ruby の Integer#[]) *)
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM < 0 THEN
          (* 添字が負なら 0 (Ruby と同じ) *)
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
        ELSE
          VMTEMP32BL := VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM;   (* 桁数 *)
          IF VMTEMP32BL >= 32 THEN
            (* 全部ずれる。左は 0、右は符号で埋まる *)
            IF VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM < 0 THEN
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := -1;
            ELSE
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            END_IF;
          ELSE
            IF VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM < 0 THEN
              (* 負は反転して正にしてからずらし、戻す。符号が保たれる *)
              VMTEMP32L := -(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM);
              VMTEMP32L := VMTEMP32L - 1;   (* ~x = -x - 1 *)
              IF VMTEMP32BL >= 16 THEN
                VMTEMP32L := VMTEMP32L / 65536;
                VMTEMP32BL := VMTEMP32BL - 16;
              END_IF;
              IF VMTEMP32BL >= 8 THEN
                VMTEMP32L := VMTEMP32L / 256;
                VMTEMP32BL := VMTEMP32BL - 8;
              END_IF;
              IF VMTEMP32BL >= 4 THEN
                VMTEMP32L := VMTEMP32L / 16;
                VMTEMP32BL := VMTEMP32BL - 4;
              END_IF;
              IF VMTEMP32BL >= 2 THEN
                VMTEMP32L := VMTEMP32L / 4;
                VMTEMP32BL := VMTEMP32BL - 2;
              END_IF;
              IF VMTEMP32BL >= 1 THEN
                VMTEMP32L := VMTEMP32L / 2;
              END_IF;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := -(VMTEMP32L);
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM - 1;   (* ~x = -x - 1 *)
            ELSE
              IF VMTEMP32BL >= 16 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM / 65536;
                VMTEMP32BL := VMTEMP32BL - 16;
              END_IF;
              IF VMTEMP32BL >= 8 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM / 256;
                VMTEMP32BL := VMTEMP32BL - 8;
              END_IF;
              IF VMTEMP32BL >= 4 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM / 16;
                VMTEMP32BL := VMTEMP32BL - 4;
              END_IF;
              IF VMTEMP32BL >= 2 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM / 4;
                VMTEMP32BL := VMTEMP32BL - 2;
              END_IF;
              IF VMTEMP32BL >= 1 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM / 2;
              END_IF;
            END_IF;
          END_IF;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := DWORD_TO_DINT(DINT_TO_DWORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM) AND DINT_TO_DWORD(1));
        END_IF;
      ELSE
        (* デバイス参照・配列・ハッシュ・文字列・整数以外への添字アクセスは未対応 *)
        VMSTATUS := 3;
        VMERROR := 2;
        EXIT;
      END_IF;

    ELSIF VMCURRENTOPCODE = 36 THEN
      (* OP_SETIDX (B): R[a][R[a+1]] = R[a+2] (デバイス・配列) *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 11 THEN
        (* デバイス参照から種別・幅・アドレスを取り出す *)
        Z8 := VMSLOTW[VMREGSLOT + VMOPERANDA].SLW1 / 16;   (* アクセス幅 *)
        Z5 := VMSLOTW[VMREGSLOT + VMOPERANDA].SLW1 - Z8 * 16;   (* デバイス種別 *)
        (* アドレス = ベース + 添字。範囲外は黙って別の場所を読み書きしてしまうため弾く *)
        (* **上も下も同じエラーなので 1 つの条件で見ます** (`in_range`) *)
        VMTEMP32L := INT_TO_DINT(VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0) + VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM;
        IF (VMTEMP32L >= 0) AND (VMTEMP32L <= 65535) THEN
          Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
        ELSE
          VMSTATUS := 3;
          VMERROR := 2;
          EXIT;
        END_IF;
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 2].SLTAG = 7 THEN
          (* 文字列を書けるのは D / W / R / ZR だけ *)
          (* **この検査は FOR の外に置く。** 中の BREAK は FOR を抜けるだけで *)
          (* 命令ループから出られず、エラーを書いてもそのまま走り続ける *)
          IF Z5 > 3 THEN
            VMSTATUS := 3;
            VMERROR := 2;
            EXIT;
          END_IF;
          (* 桁数。0 なら終端付き *)
          Z7 := Z8 / 16;
          (* 文字列スロットの見出し *)
          Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA + 2].SLNUM));
          Z4 := Z4 * 52 + 6012;
          VMTEMP32BL := INT_TO_DINT(D0Z4);   (* バイト数 *)
          (* 書く長さと埋めるバイトを決める *)
          IF Z7 = 0 THEN
            (* 終端付き。バイト列 + 0 *)
            VMTEMP32L := VMTEMP32BL + 1;
            Z8 := 0;
          ELSE
            (* 固定長。余りは FARUBY_STR_FILL *)
            VMTEMP32L := INT_TO_DINT(Z7);
            Z8 := VMSTRFILL;
          END_IF;
          (* 中身の長さ。桁からはみ出す分は切り詰める *)
          IF VMTEMP32BL > VMTEMP32L THEN
            VMTEMP32BL := VMTEMP32L;
          END_IF;
          (* ワード数。奇数バイトなら最後のワードの下位バイトは埋めるバイト *)
          Z2 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L)) + 1;
          Z2 := Z2 / 2;
          IF Z2 > 0 THEN
            Z2 := Z2 - 1;
            FOR Z3 := 0 TO Z2 DO
              Z1 := Z3 * 2;   (* 先頭バイトの位置 *)
              Z7 := Z1 + 1;
              IF INT_TO_DINT(Z7) < VMTEMP32BL THEN
                (* 2 バイトとも中身。並びが同じなのでそのまま写す *)
                Z7 := Z3 + Z4 + 4;
                Z7 := D0Z7;
              ELSE
                (* 末尾の半端なワード。バイトごとに決める *)
                Z7 := 0;
                IF INT_TO_DINT(Z1) < VMTEMP32BL THEN
                  Z7 := Z3 + Z4 + 4;
                  Z7 := D0Z7;
                  (* 上位バイトだけ中身 *)
                  VMDISPATCH := Z7 / 256;
                  Z7 := Z7 - VMDISPATCH * 256;
                  IF Z7 < 0 THEN
                    VMDISPATCH := VMDISPATCH - 1;
                  END_IF;
                  IF VMDISPATCH < 0 THEN
                    VMDISPATCH := VMDISPATCH + 256;
                  END_IF;
                  Z7 := VMDISPATCH;
                ELSE
                  IF INT_TO_DINT(Z1) < VMTEMP32L THEN
                    Z7 := Z8;
                  END_IF;
                END_IF;
                Z7 := Z7 * 256;
                Z1 := Z1 + 1;
                IF INT_TO_DINT(Z1) < VMTEMP32L THEN
                  Z7 := Z7 + Z8;
                END_IF;
              END_IF;
              (* ワードデバイスへ 1 ワード。種別は FOR に入る前に検査済み *)
              Z1 := Z3 + Z6;
              IF Z5 = 0 THEN
                D0Z1 := Z7;
              ELSIF Z5 = 1 THEN
                W0Z1 := Z7;
              ELSIF Z5 = 2 THEN
                R0Z1 := Z7;
              ELSE
                ZR0Z1 := Z7;
              END_IF;
            END_FOR;
          END_IF;
        ELSIF VMSLOT[VMREGSLOT + VMOPERANDA + 2].SLTAG = 8 THEN
          (* **検査はすべて FOR の外に置く。** 中の BREAK は FOR を抜けるだけで *)
          (* 命令ループから出られず、エラーを書いてもそのまま走り続ける *)
          (* 個別ビットには書けない。1 要素が何ビットか決まらない *)
          IF Z8 = 5 THEN
            VMSTATUS := 3;
            VMERROR := 2;
            EXIT;
          END_IF;
          (* 生成コードが知っている種別か。知らない種別は FOR に入る前に弾く *)
          VMSTRCOUNT := 0;
          IF Z5 = 0 THEN
            VMSTRCOUNT := 1;
          END_IF;
          IF Z5 = 1 THEN
            VMSTRCOUNT := 1;
          END_IF;
          IF Z5 = 2 THEN
            VMSTRCOUNT := 1;
          END_IF;
          IF Z5 = 3 THEN
            VMSTRCOUNT := 1;
          END_IF;
          IF Z5 = 4 THEN
            VMSTRCOUNT := 1;
          END_IF;
          IF Z5 = 5 THEN
            VMSTRCOUNT := 1;
          END_IF;
          IF Z5 = 6 THEN
            VMSTRCOUNT := 1;
          END_IF;
          IF Z5 = 7 THEN
            VMSTRCOUNT := 1;
          END_IF;
          IF Z5 = 8 THEN
            VMSTRCOUNT := 1;
          END_IF;
          IF VMSTRCOUNT = 0 THEN
            VMSTATUS := 3;
            VMERROR := 2;
            EXIT;
          END_IF;
          (* 刻み。幅のワード数、ビットデバイスならその 16 倍 *)
          VMSTRLIMIT := 1;
          IF Z8 = 2 THEN
            VMSTRLIMIT := 2;
          END_IF;
          IF Z8 = 3 THEN
            VMSTRLIMIT := 2;
          END_IF;
          IF Z8 = 4 THEN
            VMSTRLIMIT := 2;
          END_IF;
          IF Z5 > 3 THEN
            VMSTRLIMIT := VMSTRLIMIT * 16;
          END_IF;
          (* スロットの見出しと書き先の先頭。どちらもループの中で動かさない *)
          Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA + 2].SLNUM));
          Z4 := Z4 * 52 + 6012;
          VMSTRTEMP := Z6;   (* 書き先の先頭 *)
          VMTEMP32BL := INT_TO_DINT(D0Z4);   (* 要素数 *)
          (* 数値でない要素があった印。FOR を出てから判定する *)
          VMSTRFLAG := 0;
          IF VMTEMP32BL > 0 THEN
            Z7 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
            Z7 := Z7 - 1;
            FOR VMSTRINDEX := 0 TO Z7 DO
              Z3 := VMSTRINDEX * 4 + Z4 + 4;
              VMSTRCOUNT := 0;
              IF (VMSLOT[(Z3 - 4000) / 4].SLTAG >= 4) AND (VMSLOT[(Z3 - 4000) / 4].SLTAG <= 5) THEN
                VMSTRCOUNT := 1;
              END_IF;
              IF VMSTRCOUNT = 0 THEN
                VMSTRFLAG := 1;
              ELSE
                Z6 := VMSTRINDEX * VMSTRLIMIT + VMSTRTEMP;
                (* レジスタの値を書き込み先の幅に合わせて変換する *)
                (* 使う側の形だけを作る。Infinity や NaN の整数変換は *)
                (* 浮動小数点フォーマット異常になるため、.F 書き込みでは行わない *)
                IF Z8 = 4 THEN
                  IF VMSLOT[(Z3 - 4000) / 4].SLTAG = 5 THEN
                    VMTEMP32BF := VMSLOTF[(Z3 - 4000) / 4].SLNUM;
                  ELSE
                    VMTEMP32BF := DINT_TO_REAL(VMSLOT[(Z3 - 4000) / 4].SLNUM);   (* 整数→実数 *)
                  END_IF;
                ELSE
                  IF VMSLOT[(Z3 - 4000) / 4].SLTAG = 5 THEN
                    VMTEMP32L := REAL_TO_DINT(VMSLOTF[(Z3 - 4000) / 4].SLNUM);   (* 実数→整数 (0方向へ切り捨て) *)
                    (* この機種の実数→整数は四捨五入。0 方向へ 1 だけ戻す *)
                    IF VMSLOTF[(Z3 - 4000) / 4].SLNUM >= 0.0 THEN
                      IF DINT_TO_REAL(VMTEMP32L) > VMSLOTF[(Z3 - 4000) / 4].SLNUM THEN
                        VMTEMP32L := VMTEMP32L - 1;
                      END_IF;
                    ELSE
                      IF DINT_TO_REAL(VMTEMP32L) < VMSLOTF[(Z3 - 4000) / 4].SLNUM THEN
                        VMTEMP32L := VMTEMP32L + 1;
                      END_IF;
                    END_IF;
                  ELSE
                    VMTEMP32L := VMSLOT[(Z3 - 4000) / 4].SLNUM;
                  END_IF;
                END_IF;
                (* デバイスタイプ別書き込み *)
                (* ワードデバイス (EM, DM, ZF): Z8 (access_type) で幅を選ぶ *)
                (*   2=.L(32bit符号付き) *)
                (*   1=.U(16bit符号なし) *)
                (*   3=.D(32bit符号なし) *)
                (*   4=.F(実数) *)
                (*   それ以外=.S(16bit符号付き/既定) *)
                (* ビットデバイス (M, L, B, X, Y): 非0→ON, 0→OFF *)
                (*   true=1 / false=nil=0 なので値だけで判定できる *)
                IF Z5 = 0 THEN
                  IF Z8 = 2 THEN
                    D0Z6 := VMTEMP32;
                    D1Z6 := VMTEMP32HI;
                  ELSIF Z8 = 1 THEN
                    D0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  ELSIF Z8 = 3 THEN
                    D0Z6 := VMTEMP32;
                    D1Z6 := VMTEMP32HI;
                  ELSIF Z8 = 4 THEN
                    D0Z6 := VMTEMP32B;
                    D1Z6 := VMTEMP32BHI;
                  ELSE
                    D0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  END_IF;
                ELSIF Z5 = 1 THEN
                  IF Z8 = 2 THEN
                    W0Z6 := VMTEMP32;
                    W1Z6 := VMTEMP32HI;
                  ELSIF Z8 = 1 THEN
                    W0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  ELSIF Z8 = 3 THEN
                    W0Z6 := VMTEMP32;
                    W1Z6 := VMTEMP32HI;
                  ELSIF Z8 = 4 THEN
                    W0Z6 := VMTEMP32B;
                    W1Z6 := VMTEMP32BHI;
                  ELSE
                    W0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  END_IF;
                ELSIF Z5 = 2 THEN
                  IF Z8 = 2 THEN
                    R0Z6 := VMTEMP32;
                    R1Z6 := VMTEMP32HI;
                  ELSIF Z8 = 1 THEN
                    R0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  ELSIF Z8 = 3 THEN
                    R0Z6 := VMTEMP32;
                    R1Z6 := VMTEMP32HI;
                  ELSIF Z8 = 4 THEN
                    R0Z6 := VMTEMP32B;
                    R1Z6 := VMTEMP32BHI;
                  ELSE
                    R0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  END_IF;
                ELSIF Z5 = 3 THEN
                  IF Z8 = 2 THEN
                    ZR0Z6 := VMTEMP32;
                    ZR1Z6 := VMTEMP32HI;
                  ELSIF Z8 = 1 THEN
                    ZR0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  ELSIF Z8 = 3 THEN
                    ZR0Z6 := VMTEMP32;
                    ZR1Z6 := VMTEMP32HI;
                  ELSIF Z8 = 4 THEN
                    ZR0Z6 := VMTEMP32B;
                    ZR1Z6 := VMTEMP32BHI;
                  ELSE
                    ZR0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  END_IF;
                ELSIF Z5 = 4 THEN
                  IF Z8 = 5 THEN
                    IF VMTEMP32L <> 0 THEN
                      M0Z6 := TRUE;
                    ELSE
                      M0Z6 := FALSE;
                    END_IF;
                  ELSE
                    IF Z8 = 2 THEN
                      K8M0Z6 := VMTEMP32L;
                    ELSIF Z8 = 1 THEN
                      K4M0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                    ELSIF Z8 = 3 THEN
                      K8M0Z6 := VMTEMP32L;
                    ELSIF Z8 = 4 THEN
                      K8M0Z6 := VMTEMP32BL;
                    ELSE
                      K4M0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                    END_IF;
                  END_IF;
                ELSIF Z5 = 5 THEN
                  IF Z8 = 5 THEN
                    IF VMTEMP32L <> 0 THEN
                      L0Z6 := TRUE;
                    ELSE
                      L0Z6 := FALSE;
                    END_IF;
                  ELSE
                    IF Z8 = 2 THEN
                      K8L0Z6 := VMTEMP32L;
                    ELSIF Z8 = 1 THEN
                      K4L0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                    ELSIF Z8 = 3 THEN
                      K8L0Z6 := VMTEMP32L;
                    ELSIF Z8 = 4 THEN
                      K8L0Z6 := VMTEMP32BL;
                    ELSE
                      K4L0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                    END_IF;
                  END_IF;
                ELSIF Z5 = 6 THEN
                  IF Z8 = 5 THEN
                    IF VMTEMP32L <> 0 THEN
                      B0Z6 := TRUE;
                    ELSE
                      B0Z6 := FALSE;
                    END_IF;
                  ELSE
                    IF Z8 = 2 THEN
                      K8B0Z6 := VMTEMP32L;
                    ELSIF Z8 = 1 THEN
                      K4B0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                    ELSIF Z8 = 3 THEN
                      K8B0Z6 := VMTEMP32L;
                    ELSIF Z8 = 4 THEN
                      K8B0Z6 := VMTEMP32BL;
                    ELSE
                      K4B0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                    END_IF;
                  END_IF;
                ELSIF Z5 = 7 THEN
                  IF Z8 = 5 THEN
                    IF VMTEMP32L <> 0 THEN
                      X0Z6 := TRUE;
                    ELSE
                      X0Z6 := FALSE;
                    END_IF;
                  ELSE
                    IF Z8 = 2 THEN
                      K8X0Z6 := VMTEMP32L;
                    ELSIF Z8 = 1 THEN
                      K4X0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                    ELSIF Z8 = 3 THEN
                      K8X0Z6 := VMTEMP32L;
                    ELSIF Z8 = 4 THEN
                      K8X0Z6 := VMTEMP32BL;
                    ELSE
                      K4X0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                    END_IF;
                  END_IF;
                ELSIF Z5 = 8 THEN
                  IF Z8 = 5 THEN
                    IF VMTEMP32L <> 0 THEN
                      Y0Z6 := TRUE;
                    ELSE
                      Y0Z6 := FALSE;
                    END_IF;
                  ELSE
                    IF Z8 = 2 THEN
                      K8Y0Z6 := VMTEMP32L;
                    ELSIF Z8 = 1 THEN
                      K4Y0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                    ELSIF Z8 = 3 THEN
                      K8Y0Z6 := VMTEMP32L;
                    ELSIF Z8 = 4 THEN
                      K8Y0Z6 := VMTEMP32BL;
                    ELSE
                      K4Y0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                    END_IF;
                  END_IF;
                ELSE
                  (* 呼ぶ側が種別を確かめている。ここへは来ない *)
                  VMDISPATCH := 0;
                END_IF;
              END_IF;
            END_FOR;
          END_IF;
          IF VMSTRFLAG = 1 THEN
            (* 数値でない要素があった。入れ子の書き出し方は決めていない *)
            VMSTATUS := 3;
            VMERROR := 2;
            EXIT;
          END_IF;
        ELSIF VMSLOT[VMREGSLOT + VMOPERANDA + 2].SLTAG = 9 THEN
          (* ハッシュはデバイスへ写せない。鍵の並べ方が決まらない *)
          VMSTATUS := 3;
          VMERROR := 2;
          EXIT;
        ELSIF Z8 >= 6 THEN
          (* 文字列の桁 (T) に文字列以外を書こうとした *)
          VMSTATUS := 3;
          VMERROR := 2;
          EXIT;
        ELSE
          (* レジスタの値を書き込み先の幅に合わせて変換する *)
          (* 使う側の形だけを作る。Infinity や NaN の整数変換は *)
          (* 浮動小数点フォーマット異常になるため、.F 書き込みでは行わない *)
          IF Z8 = 4 THEN
            IF VMSLOT[VMREGSLOT + VMOPERANDA + 2].SLTAG = 5 THEN
              VMTEMP32BF := VMSLOTF[VMREGSLOT + VMOPERANDA + 2].SLNUM;
            ELSE
              VMTEMP32BF := DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA + 2].SLNUM);   (* 整数→実数 *)
            END_IF;
          ELSE
            IF VMSLOT[VMREGSLOT + VMOPERANDA + 2].SLTAG = 5 THEN
              VMTEMP32L := REAL_TO_DINT(VMSLOTF[VMREGSLOT + VMOPERANDA + 2].SLNUM);   (* 実数→整数 (0方向へ切り捨て) *)
              (* この機種の実数→整数は四捨五入。0 方向へ 1 だけ戻す *)
              IF VMSLOTF[VMREGSLOT + VMOPERANDA + 2].SLNUM >= 0.0 THEN
                IF DINT_TO_REAL(VMTEMP32L) > VMSLOTF[VMREGSLOT + VMOPERANDA + 2].SLNUM THEN
                  VMTEMP32L := VMTEMP32L - 1;
                END_IF;
              ELSE
                IF DINT_TO_REAL(VMTEMP32L) < VMSLOTF[VMREGSLOT + VMOPERANDA + 2].SLNUM THEN
                  VMTEMP32L := VMTEMP32L + 1;
                END_IF;
              END_IF;
            ELSE
              VMTEMP32L := VMSLOT[VMREGSLOT + VMOPERANDA + 2].SLNUM;
            END_IF;
          END_IF;
          (* デバイスタイプ別書き込み *)
          (* ワードデバイス (EM, DM, ZF): Z8 (access_type) で幅を選ぶ *)
          (*   2=.L(32bit符号付き) *)
          (*   1=.U(16bit符号なし) *)
          (*   3=.D(32bit符号なし) *)
          (*   4=.F(実数) *)
          (*   それ以外=.S(16bit符号付き/既定) *)
          (* ビットデバイス (M, L, B, X, Y): 非0→ON, 0→OFF *)
          (*   true=1 / false=nil=0 なので値だけで判定できる *)
          IF Z5 = 0 THEN
            IF Z8 = 2 THEN
              D0Z6 := VMTEMP32;
              D1Z6 := VMTEMP32HI;
            ELSIF Z8 = 1 THEN
              D0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            ELSIF Z8 = 3 THEN
              D0Z6 := VMTEMP32;
              D1Z6 := VMTEMP32HI;
            ELSIF Z8 = 4 THEN
              D0Z6 := VMTEMP32B;
              D1Z6 := VMTEMP32BHI;
            ELSE
              D0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            END_IF;
          ELSIF Z5 = 1 THEN
            IF Z8 = 2 THEN
              W0Z6 := VMTEMP32;
              W1Z6 := VMTEMP32HI;
            ELSIF Z8 = 1 THEN
              W0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            ELSIF Z8 = 3 THEN
              W0Z6 := VMTEMP32;
              W1Z6 := VMTEMP32HI;
            ELSIF Z8 = 4 THEN
              W0Z6 := VMTEMP32B;
              W1Z6 := VMTEMP32BHI;
            ELSE
              W0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            END_IF;
          ELSIF Z5 = 2 THEN
            IF Z8 = 2 THEN
              R0Z6 := VMTEMP32;
              R1Z6 := VMTEMP32HI;
            ELSIF Z8 = 1 THEN
              R0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            ELSIF Z8 = 3 THEN
              R0Z6 := VMTEMP32;
              R1Z6 := VMTEMP32HI;
            ELSIF Z8 = 4 THEN
              R0Z6 := VMTEMP32B;
              R1Z6 := VMTEMP32BHI;
            ELSE
              R0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            END_IF;
          ELSIF Z5 = 3 THEN
            IF Z8 = 2 THEN
              ZR0Z6 := VMTEMP32;
              ZR1Z6 := VMTEMP32HI;
            ELSIF Z8 = 1 THEN
              ZR0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            ELSIF Z8 = 3 THEN
              ZR0Z6 := VMTEMP32;
              ZR1Z6 := VMTEMP32HI;
            ELSIF Z8 = 4 THEN
              ZR0Z6 := VMTEMP32B;
              ZR1Z6 := VMTEMP32BHI;
            ELSE
              ZR0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            END_IF;
          ELSIF Z5 = 4 THEN
            IF Z8 = 5 THEN
              IF VMTEMP32L <> 0 THEN
                M0Z6 := TRUE;
              ELSE
                M0Z6 := FALSE;
              END_IF;
            ELSE
              IF Z8 = 2 THEN
                K8M0Z6 := VMTEMP32L;
              ELSIF Z8 = 1 THEN
                K4M0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
              ELSIF Z8 = 3 THEN
                K8M0Z6 := VMTEMP32L;
              ELSIF Z8 = 4 THEN
                K8M0Z6 := VMTEMP32BL;
              ELSE
                K4M0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
              END_IF;
            END_IF;
          ELSIF Z5 = 5 THEN
            IF Z8 = 5 THEN
              IF VMTEMP32L <> 0 THEN
                L0Z6 := TRUE;
              ELSE
                L0Z6 := FALSE;
              END_IF;
            ELSE
              IF Z8 = 2 THEN
                K8L0Z6 := VMTEMP32L;
              ELSIF Z8 = 1 THEN
                K4L0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
              ELSIF Z8 = 3 THEN
                K8L0Z6 := VMTEMP32L;
              ELSIF Z8 = 4 THEN
                K8L0Z6 := VMTEMP32BL;
              ELSE
                K4L0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
              END_IF;
            END_IF;
          ELSIF Z5 = 6 THEN
            IF Z8 = 5 THEN
              IF VMTEMP32L <> 0 THEN
                B0Z6 := TRUE;
              ELSE
                B0Z6 := FALSE;
              END_IF;
            ELSE
              IF Z8 = 2 THEN
                K8B0Z6 := VMTEMP32L;
              ELSIF Z8 = 1 THEN
                K4B0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
              ELSIF Z8 = 3 THEN
                K8B0Z6 := VMTEMP32L;
              ELSIF Z8 = 4 THEN
                K8B0Z6 := VMTEMP32BL;
              ELSE
                K4B0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
              END_IF;
            END_IF;
          ELSIF Z5 = 7 THEN
            IF Z8 = 5 THEN
              IF VMTEMP32L <> 0 THEN
                X0Z6 := TRUE;
              ELSE
                X0Z6 := FALSE;
              END_IF;
            ELSE
              IF Z8 = 2 THEN
                K8X0Z6 := VMTEMP32L;
              ELSIF Z8 = 1 THEN
                K4X0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
              ELSIF Z8 = 3 THEN
                K8X0Z6 := VMTEMP32L;
              ELSIF Z8 = 4 THEN
                K8X0Z6 := VMTEMP32BL;
              ELSE
                K4X0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
              END_IF;
            END_IF;
          ELSIF Z5 = 8 THEN
            IF Z8 = 5 THEN
              IF VMTEMP32L <> 0 THEN
                Y0Z6 := TRUE;
              ELSE
                Y0Z6 := FALSE;
              END_IF;
            ELSE
              IF Z8 = 2 THEN
                K8Y0Z6 := VMTEMP32L;
              ELSIF Z8 = 1 THEN
                K4Y0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
              ELSIF Z8 = 3 THEN
                K8Y0Z6 := VMTEMP32L;
              ELSIF Z8 = 4 THEN
                K8Y0Z6 := VMTEMP32BL;
              ELSE
                K4Y0Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
              END_IF;
            END_IF;
          ELSE
            VMSTATUS := 3;
            VMERROR := 2;
            EXIT;
          END_IF;
        END_IF;
      ELSIF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 8 THEN
        (* スロットの見出し。R[a] を書き換える前に読む *)
        Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
        Z4 := Z4 * 52 + 6012;
        VMTEMP32BL := INT_TO_DINT(D0Z4);   (* 要素数 *)
        (* 負の添字は後ろから数える (Ruby の a[-1] は最後の要素) *)
        VMTEMP32L := VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM;
        IF VMTEMP32L < 0 THEN
          VMTEMP32L := VMTEMP32L + VMTEMP32BL;
        END_IF;
        IF VMTEMP32L < 0 THEN
          (* 後ろから数えても先頭より前 (Ruby は IndexError) *)
          VMSTATUS := 3;
          VMERROR := 2;
          EXIT;
        END_IF;
        IF VMTEMP32L >= 12 THEN
          (* 1 スロットの容量を超える位置 *)
          VMSTATUS := 3;
          VMERROR := 10;
          EXIT;
        END_IF;
        (* 要素数を超える位置への代入は、間を nil で埋めて伸ばす *)
        IF VMTEMP32L > VMTEMP32BL THEN
          Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));   (* 埋め始め (今の要素数) *)
          Z7 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
          Z7 := Z7 - 1;   (* 埋め終わり。ここは添字 > 要素数 >= 0 なので 0 未満にならない *)
          FOR Z8 := Z6 TO Z7 DO
            Z5 := Z8 * 4 + Z4 + 4;
            VMSLOT[(Z5 - 4000) / 4].SLNUM := 0;
            VMSLOT[(Z5 - 4000) / 4].SLTAG := 1;
          END_FOR;
        END_IF;
        IF VMTEMP32L >= VMTEMP32BL THEN
          Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
          D0Z4 := Z6 + 1;   (* 要素数を伸ばす *)
        END_IF;
        Z5 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
        Z5 := Z5 * 4 + Z4 + 4;
        VMSLOT[(Z5 - 4000) / 4].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA + 2].SLNUM;
        VMSLOT[(Z5 - 4000) / 4].SLTAG := VMSLOT[VMREGSLOT + VMOPERANDA + 2].SLTAG;
      ELSIF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 9 THEN
        (* 鍵の配列の見出し。R[a] を書き換える前に読む *)
        Z4 := VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0;
        Z4 := Z4 * 52 + 6012;
        VMTEMP32BL := INT_TO_DINT(D0Z4);   (* 組の数 *)
        Z5 := VMSLOTW[VMREGSLOT + VMOPERANDA].SLW1;   (* 値の配列 *)
        Z5 := Z5 * 52 + 6012;
        (* 鍵を先頭から探す。一致は型と値の両方 (Ruby の eql? と同じ) *)
        VMTEMP32L := -1;
        IF VMTEMP32BL > 0 THEN
          Z8 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
          Z8 := Z8 - 1;
          FOR Z6 := 0 TO Z8 DO
            IF VMTEMP32L < 0 THEN
              (* 最初に一致したものを採る *)
              Z7 := Z6 * 4 + Z4 + 4;
              IF VMSLOT[(Z7 - 4000) / 4].SLTAG = VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG THEN
                IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 7 THEN
                  (* 文字列の鍵は中身で照合する。スロットが違っても同じ鍵 *)
                  (* 文字列は中身で比べる。スロット番号ではない *)
                  (* Z3 を借りる。返すまでの間に呼ぶ側の値を壊さないため *)
                  VMSTRSAVEDZ := Z3;
                  VMSTRFLAG := 0;
                  Z3 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[(Z7 - 4000) / 4].SLNUM));
                  Z3 := Z3 * 52 + 6012;
                  VMSTRTEMP := D0Z3;   (* バイト数 *)
                  Z3 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM));
                  Z3 := Z3 * 52 + 6012;
                  IF VMSTRTEMP = D0Z3 THEN
                    (* バイト数が同じ。ここから中身を見る *)
                    VMSTRFLAG := 1;
                    VMSTRLIMIT := VMSTRTEMP + 1;
                    VMSTRLIMIT := VMSTRLIMIT / 2;   (* ワード数 *)
                    IF VMSTRLIMIT > 0 THEN
                      VMSTRLIMIT := VMSTRLIMIT - 1;
                      FOR VMSTRINDEX := 0 TO VMSTRLIMIT DO
                        Z3 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[(Z7 - 4000) / 4].SLNUM));
                        Z3 := Z3 * 52 + 6012;
                        Z3 := VMSTRINDEX + Z3 + 4;
                        VMSTRTEMP := D0Z3;
                        Z3 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM));
                        Z3 := Z3 * 52 + 6012;
                        Z3 := VMSTRINDEX + Z3 + 4;
                        IF VMSTRTEMP <> D0Z3 THEN
                          VMSTRFLAG := 0;
                        END_IF;
                      END_FOR;
                    END_IF;
                  END_IF;
                  (* 借りた Z3 を返す *)
                  Z3 := VMSTRSAVEDZ;
                  IF VMSTRFLAG = 1 THEN
                    VMTEMP32L := INT_TO_DINT(Z6);
                  END_IF;
                ELSE
                  IF VMSLOT[(Z7 - 4000) / 4].SLNUM = VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
                    VMTEMP32L := INT_TO_DINT(Z6);
                  END_IF;
                END_IF;
              END_IF;
            END_IF;
          END_FOR;
        END_IF;
        IF VMTEMP32L >= 0 THEN
          (* 既にある鍵は値だけ差し替える *)
          Z7 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
          Z7 := Z7 * 4 + Z5 + 4;
          VMSLOT[(Z7 - 4000) / 4].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA + 2].SLNUM;
          VMSLOT[(Z7 - 4000) / 4].SLTAG := VMSLOT[VMREGSLOT + VMOPERANDA + 2].SLTAG;
        ELSE
          (* 新しい鍵は鍵と値の両方の末尾に足す *)
          IF VMTEMP32BL >= 12 THEN
            (* 1 スロットの容量がいっぱい *)
            VMSTATUS := 3;
            VMERROR := 10;
            EXIT;
          END_IF;
          VMTEMP32L := VMTEMP32BL;
          Z7 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
          Z7 := Z7 * 4 + Z4 + 4;
          VMSLOT[(Z7 - 4000) / 4].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM;
          VMSLOT[(Z7 - 4000) / 4].SLTAG := VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG;
          Z7 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
          Z7 := Z7 * 4 + Z5 + 4;
          VMSLOT[(Z7 - 4000) / 4].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA + 2].SLNUM;
          VMSLOT[(Z7 - 4000) / 4].SLTAG := VMSLOT[VMREGSLOT + VMOPERANDA + 2].SLTAG;
          Z8 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
          Z8 := Z8 + 1;   (* 組の数を 1 増やす *)
          D0Z4 := Z8;
          D0Z5 := Z8;
        END_IF;
      ELSE
        (* デバイス参照・配列・ハッシュ以外への添字代入は未対応 *)
        VMSTATUS := 3;
        VMERROR := 2;
        EXIT;
      END_IF;

    ELSIF VMCURRENTOPCODE = 37 THEN
      (* OP_JMP (S): PC += signed16(a) *)
      (* 16bit big-endian: hi byte, lo byte *)
      Z3 := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      Z4 := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDA := Z3 * 256 + Z4;
      VMEXT2 := 0;
      VMPC := VMPC + VMOPERANDA;

    ELSIF VMCURRENTOPCODE = 38 THEN
      (* OP_JMPIF (BS): if R[a] が真 then PC += signed16(b) *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      (* 16bit big-endian: hi byte, lo byte *)
      Z3 := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      Z4 := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := Z3 * 256 + Z4;
      VMEXT2 := 0;
      IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG > 2 THEN
        VMPC := VMPC + VMOPERANDB;
      END_IF;

    ELSIF VMCURRENTOPCODE = 39 THEN
      (* OP_JMPNOT (BS): if R[a] が偽 (nil/false) then PC += signed16(b) *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      (* 16bit big-endian: hi byte, lo byte *)
      Z3 := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      Z4 := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := Z3 * 256 + Z4;
      VMEXT2 := 0;
      IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG <= 2 THEN
        VMPC := VMPC + VMOPERANDB;
      END_IF;

    ELSE
      (* 未知のオペコード: エラー *)
      VMSTATUS := 3;
      VMERROR := VMCURRENTOPCODE;
      EXIT;

    END_IF;
  ELSIF VMCURRENTOPCODE <= 60 THEN
    (* オペコード 0x28 - 0x3C *)
    IF VMCURRENTOPCODE = 40 THEN
      (* OP_JMPNIL (BS): if R[a] が nil then PC += signed16(b) *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      (* 16bit big-endian: hi byte, lo byte *)
      Z3 := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      Z4 := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := Z3 * 256 + Z4;
      VMEXT2 := 0;
      IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 1 THEN
        VMPC := VMPC + VMOPERANDB;
      END_IF;

    ELSIF VMCURRENTOPCODE = 47 THEN
      (* OP_SEND (BBB): R[a] = R[a].symbols[b](R[a+1]..) *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMOPERANDC := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      (* シンボル表参照 (4ワード/エントリ) *)
      Z3 := VMOPERANDB * 4 + VMCURSYMBOLS;
      Z5 := ZR0Z3;   (* メソッド番号 *)
      Z7 := Z3 + 2;
      Z8 := ZR0Z7;   (* 引数の数 *)
      Z7 := Z3 + 3;
      Z4 := ZR0Z7;   (* シンボル種別 *)
      IF Z4 <> 2 THEN
        (* メソッド名でないシンボルへの呼び出し *)
        VMSTATUS := 3;
        VMERROR := 3;
        EXIT;
      END_IF;
      Z3 := Z3 + 1;
      Z6 := ZR0Z3;   (* ユーザー定義メソッドID *)
      IF Z5 <> 0 THEN
        (* 組み込みメソッド。フレームを積まずその場で計算する *)
        (* new だけは引数の数を突き合わせない。クラスごとに違うので *)
        (* initialize の OP_ENTER に任せる *)
        IF Z5 <> 28 THEN
          IF VMOPERANDC <> Z8 THEN
            (* 引数の数が定義と違う *)
            (* オペランドは位置引数とキーワード引数の数を4ビットずつ詰めたもの。 *)
            (* 普通の呼び出しでは引数の数と一致し、スプラットやキーワード付きは弾かれる *)
            VMSTATUS := 3;
            VMERROR := 3;
            EXIT;
          END_IF;
        END_IF;
        (* メソッド番号の区分ごとにレシーバのタグの範囲を見る (METHOD_RECEIVER_GROUPS) *)
        (* 3 未満 (!= と !) はどの型でも呼べる *)
        IF Z5 >= 3 THEN
          IF Z5 <= 17 THEN
            (* 数値 (タグ 4-5) *)
            IF (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG < 4) OR (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG > 5) THEN
              VMSTATUS := 3;
              VMERROR := 4;
              EXIT;
            END_IF;
          ELSIF Z5 <= 19 THEN
            (* 文字列・配列・ハッシュ (タグ 7-9) *)
            IF (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG < 7) OR (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG > 9) THEN
              VMSTATUS := 3;
              VMERROR := 4;
              EXIT;
            END_IF;
          ELSIF Z5 <= 20 THEN
            (* 整数・文字列・配列 (タグ 4-8) *)
            IF (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG < 4) OR (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG > 8) THEN
              VMSTATUS := 3;
              VMERROR := 4;
              EXIT;
            END_IF;
          ELSIF Z5 <= 21 THEN
            (* 配列・ハッシュ (タグ 8-9) *)
            IF (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG < 8) OR (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG > 9) THEN
              VMSTATUS := 3;
              VMERROR := 4;
              EXIT;
            END_IF;
          ELSIF Z5 <= 22 THEN
            (* 配列 (タグ 8) *)
            IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG <> 8 THEN
              VMSTATUS := 3;
              VMERROR := 4;
              EXIT;
            END_IF;
          ELSIF Z5 <= 25 THEN
            (* ハッシュ (タグ 9) *)
            IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG <> 9 THEN
              VMSTATUS := 3;
              VMERROR := 4;
              EXIT;
            END_IF;
          ELSIF Z5 <= 26 THEN
            (* デバイス参照 (タグ 11) *)
            IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG <> 11 THEN
              VMSTATUS := 3;
              VMERROR := 4;
              EXIT;
            END_IF;
          ELSIF Z5 <= 27 THEN
            (* self (タグ 10) *)
            IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG <> 10 THEN
              VMSTATUS := 3;
              VMERROR := 4;
              EXIT;
            END_IF;
          ELSIF Z5 <= 28 THEN
            (* クラス (タグ 13-14) *)
            IF (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG < 13) OR (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG > 14) THEN
              VMSTATUS := 3;
              VMERROR := 4;
              EXIT;
            END_IF;
          ELSIF Z5 <= 31 THEN
            (* 配列・ハッシュ (タグ 8-9) *)
            IF (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG < 8) OR (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG > 9) THEN
              VMSTATUS := 3;
              VMERROR := 4;
              EXIT;
            END_IF;
          ELSE
            (* 文字列 (タグ 7) *)
            IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG <> 7 THEN
              VMSTATUS := 3;
              VMERROR := 4;
              EXIT;
            END_IF;
          END_IF;
        END_IF;
        IF Z5 = 1 THEN
          (* != *)
          (* 数値は型が違っても値で比べる (Ruby では 1 == 1.0 は真) *)
          (* 数値以外は型と値の両方が一致したときだけ真 (nil == false は偽) *)
          (* 結果を R[a] に書くと比較元が壊れるため、先に判定してから代入する *)
          VMTEMP32 := 0;
          (* シンボルや配列のタグは 4 より大きいので、上限も見ないと *)
          (* 番号やスロット番号が数値として比べられてしまう *)
          Z3 := 0;
          IF (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG >= 4) AND (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG <= 5) THEN
            Z3 := 1;
          END_IF;
          Z4 := 0;
          IF (VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG >= 4) AND (VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG <= 5) THEN
            Z4 := 1;
          END_IF;
          IF Z3 = 1 THEN
            IF Z4 = 1 THEN
              IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 5 THEN
                IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 5 THEN
                  IF VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM = VMSLOTF[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
                    VMTEMP32 := 1;
                  END_IF;
                ELSE
                  IF VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM = DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM) THEN
                    VMTEMP32 := 1;
                  END_IF;
                END_IF;
              ELSE
                IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 5 THEN
                  IF DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM) = VMSLOTF[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
                    VMTEMP32 := 1;
                  END_IF;
                ELSE
                  IF VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM = VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
                    VMTEMP32 := 1;
                  END_IF;
                END_IF;
              END_IF;
            ELSE
              (* 数値と非数値は等しくない *)
              VMDISPATCH := 0;
            END_IF;
          ELSE
            IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG THEN
              IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 7 THEN
                (* 文字列は中身で比べる。スロット番号ではない *)
                (* Z3 を借りる。返すまでの間に呼ぶ側の値を壊さないため *)
                VMSTRSAVEDZ := Z3;
                VMSTRFLAG := 0;
                Z3 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
                Z3 := Z3 * 52 + 6012;
                VMSTRTEMP := D0Z3;   (* バイト数 *)
                Z3 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM));
                Z3 := Z3 * 52 + 6012;
                IF VMSTRTEMP = D0Z3 THEN
                  (* バイト数が同じ。ここから中身を見る *)
                  VMSTRFLAG := 1;
                  VMSTRLIMIT := VMSTRTEMP + 1;
                  VMSTRLIMIT := VMSTRLIMIT / 2;   (* ワード数 *)
                  IF VMSTRLIMIT > 0 THEN
                    VMSTRLIMIT := VMSTRLIMIT - 1;
                    FOR VMSTRINDEX := 0 TO VMSTRLIMIT DO
                      Z3 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
                      Z3 := Z3 * 52 + 6012;
                      Z3 := VMSTRINDEX + Z3 + 4;
                      VMSTRTEMP := D0Z3;
                      Z3 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM));
                      Z3 := Z3 * 52 + 6012;
                      Z3 := VMSTRINDEX + Z3 + 4;
                      IF VMSTRTEMP <> D0Z3 THEN
                        VMSTRFLAG := 0;
                      END_IF;
                    END_FOR;
                  END_IF;
                END_IF;
                (* 借りた Z3 を返す *)
                Z3 := VMSTRSAVEDZ;
                IF VMSTRFLAG = 1 THEN
                  VMTEMP32 := 1;
                END_IF;
              ELSE
                IF VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM = VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
                  VMTEMP32 := 1;
                END_IF;
              END_IF;
            END_IF;
          END_IF;
          IF VMTEMP32 = 1 THEN
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
          END_IF;
        ELSIF Z5 = 2 THEN
          (* ! *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG > 2 THEN
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
          END_IF;
        ELSIF Z5 = 3 THEN
          (* % *)
          (* 整数どうしのみ。実数の % は未対応 *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 4 THEN
            IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 4 THEN
              IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM <> 0 THEN
                VMTEMP32L := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM;   (* 被除数を退避 *)
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM / VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM;   (* 0方向へ切り捨てた商 *)
                VMTEMP32BL := VMTEMP32L - VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM * VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM;   (* 余り *)
                IF VMTEMP32BL <> 0 THEN
                  (* 符号が違うときだけ除数を足して符号を合わせる *)
                  IF VMTEMP32L < 0 THEN
                    IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM > 0 THEN
                      VMTEMP32BL := VMTEMP32BL + VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM;
                    END_IF;
                  ELSE
                    IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM < 0 THEN
                      VMTEMP32BL := VMTEMP32BL + VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM;
                    END_IF;
                  END_IF;
                END_IF;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32BL;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
              ELSE
                VMSTATUS := 3;
                VMERROR := 1;
                EXIT;
              END_IF;
            ELSE
              VMSTATUS := 3;
              VMERROR := 4;
              EXIT;
            END_IF;
          ELSE
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
        ELSIF Z5 = 4 THEN
          (* abs *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 5 THEN
            IF VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM < 0.0 THEN
              VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := 0.0 - VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM;
            END_IF;
          ELSE
            IF VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM < 0 THEN
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0 - VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM;
            END_IF;
          END_IF;
        ELSIF Z5 = 5 THEN
          (* to_i *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 5 THEN
            (* 0 方向へ切り捨て (Ruby の Float#to_i と同じ) *)
            VMTEMP32L := REAL_TO_DINT(VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM);
            (* この機種の実数→整数は四捨五入。0 方向へ 1 だけ戻す *)
            IF VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM >= 0.0 THEN
              IF DINT_TO_REAL(VMTEMP32L) > VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM THEN
                VMTEMP32L := VMTEMP32L - 1;
              END_IF;
            ELSE
              IF DINT_TO_REAL(VMTEMP32L) < VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM THEN
                VMTEMP32L := VMTEMP32L + 1;
              END_IF;
            END_IF;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          END_IF;
        ELSIF Z5 = 6 THEN
          (* to_f *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 4 THEN
            (* 整数→実数。同じスロットを .L で読んで .F で書くためスクラッチを挟む *)
            VMTEMP32BF := DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM);
            VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32BF;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
          END_IF;
        ELSIF Z5 = 7 THEN
          (* floor *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 5 THEN
            (* KV の実数→整数は 0 方向へ切り捨て。負で端数があるときだけ 1 引く *)
            VMTEMP32L := REAL_TO_DINT(VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM);
            (* この機種の実数→整数は四捨五入。0 方向へ 1 だけ戻す *)
            IF VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM >= 0.0 THEN
              IF DINT_TO_REAL(VMTEMP32L) > VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM THEN
                VMTEMP32L := VMTEMP32L - 1;
              END_IF;
            ELSE
              IF DINT_TO_REAL(VMTEMP32L) < VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM THEN
                VMTEMP32L := VMTEMP32L + 1;
              END_IF;
            END_IF;
            IF VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM < 0.0 THEN
              IF DINT_TO_REAL(VMTEMP32L) <> VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM THEN
                VMTEMP32L := VMTEMP32L - 1;
              END_IF;
            END_IF;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          END_IF;
        ELSIF Z5 = 8 THEN
          (* round *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 5 THEN
            (* Ruby の round は 0 から遠い方へ丸める (2.5→3, -2.5→-3) *)
            IF VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM >= 0.0 THEN
              VMTEMP32BF := VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM + 0.5;
            ELSE
              VMTEMP32BF := VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM - 0.5;
            END_IF;
            VMTEMP32L := REAL_TO_DINT(VMTEMP32BF);
            (* この機種の実数→整数は四捨五入。0 方向へ 1 だけ戻す *)
            IF VMTEMP32BF >= 0.0 THEN
              IF DINT_TO_REAL(VMTEMP32L) > VMTEMP32BF THEN
                VMTEMP32L := VMTEMP32L - 1;
              END_IF;
            ELSE
              IF DINT_TO_REAL(VMTEMP32L) < VMTEMP32BF THEN
                VMTEMP32L := VMTEMP32L + 1;
              END_IF;
            END_IF;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32L;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          END_IF;
        ELSIF Z5 = 9 THEN
          (* -@ *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 5 THEN
            VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := 0.0 - VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0 - VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM;
          END_IF;
        ELSIF Z5 = 10 THEN
          (* +@ *)
          (* +x は何もしない (Ruby と同じ) *)
          VMDISPATCH := 0;
        ELSIF Z5 = 13 THEN
          (* & *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG <> 4 THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
          IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG <> 4 THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := DWORD_TO_DINT(DINT_TO_DWORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM) AND DINT_TO_DWORD(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM));
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
        ELSIF Z5 = 14 THEN
          (* | *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG <> 4 THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
          IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG <> 4 THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := DWORD_TO_DINT(DINT_TO_DWORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM) OR DINT_TO_DWORD(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM));
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
        ELSIF Z5 = 15 THEN
          (* ^ *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG <> 4 THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
          IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG <> 4 THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := DWORD_TO_DINT(DINT_TO_DWORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM) XOR DINT_TO_DWORD(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM));
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
        ELSIF Z5 = 16 THEN
          (* ~ *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG <> 4 THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := -(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM);
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM - 1;   (* ~x = -x - 1 *)
        ELSIF Z5 = 17 THEN
          (* >> *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG <> 4 THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
          IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG <> 4 THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
          VMTEMP32BL := VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM;   (* 桁数 *)
          IF VMTEMP32BL < 0 THEN
            (* 桁数が負なら向きが逆 (Ruby と同じ) *)
            VMTEMP32BL := 0 - VMTEMP32BL;
            IF VMTEMP32BL >= 32 THEN
              (* 全部ずれる。左は 0、右は符号で埋まる *)
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            ELSE
              IF VMTEMP32BL >= 16 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM * 65536;
                VMTEMP32BL := VMTEMP32BL - 16;
              END_IF;
              IF VMTEMP32BL >= 8 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM * 256;
                VMTEMP32BL := VMTEMP32BL - 8;
              END_IF;
              IF VMTEMP32BL >= 4 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM * 16;
                VMTEMP32BL := VMTEMP32BL - 4;
              END_IF;
              IF VMTEMP32BL >= 2 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM * 4;
                VMTEMP32BL := VMTEMP32BL - 2;
              END_IF;
              IF VMTEMP32BL >= 1 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM * 2;
              END_IF;
            END_IF;
          ELSE
            IF VMTEMP32BL >= 32 THEN
              (* 全部ずれる。左は 0、右は符号で埋まる *)
              IF VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM < 0 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := -1;
              ELSE
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
              END_IF;
            ELSE
              IF VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM < 0 THEN
                (* 負は反転して正にしてからずらし、戻す。符号が保たれる *)
                VMTEMP32L := -(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM);
                VMTEMP32L := VMTEMP32L - 1;   (* ~x = -x - 1 *)
                IF VMTEMP32BL >= 16 THEN
                  VMTEMP32L := VMTEMP32L / 65536;
                  VMTEMP32BL := VMTEMP32BL - 16;
                END_IF;
                IF VMTEMP32BL >= 8 THEN
                  VMTEMP32L := VMTEMP32L / 256;
                  VMTEMP32BL := VMTEMP32BL - 8;
                END_IF;
                IF VMTEMP32BL >= 4 THEN
                  VMTEMP32L := VMTEMP32L / 16;
                  VMTEMP32BL := VMTEMP32BL - 4;
                END_IF;
                IF VMTEMP32BL >= 2 THEN
                  VMTEMP32L := VMTEMP32L / 4;
                  VMTEMP32BL := VMTEMP32BL - 2;
                END_IF;
                IF VMTEMP32BL >= 1 THEN
                  VMTEMP32L := VMTEMP32L / 2;
                END_IF;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := -(VMTEMP32L);
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM - 1;   (* ~x = -x - 1 *)
              ELSE
                IF VMTEMP32BL >= 16 THEN
                  VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM / 65536;
                  VMTEMP32BL := VMTEMP32BL - 16;
                END_IF;
                IF VMTEMP32BL >= 8 THEN
                  VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM / 256;
                  VMTEMP32BL := VMTEMP32BL - 8;
                END_IF;
                IF VMTEMP32BL >= 4 THEN
                  VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM / 16;
                  VMTEMP32BL := VMTEMP32BL - 4;
                END_IF;
                IF VMTEMP32BL >= 2 THEN
                  VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM / 4;
                  VMTEMP32BL := VMTEMP32BL - 2;
                END_IF;
                IF VMTEMP32BL >= 1 THEN
                  VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM / 2;
                END_IF;
              END_IF;
            END_IF;
          END_IF;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
        ELSIF Z5 = 18 THEN
          (* length *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 9 THEN
            (* 鍵の配列の見出し。R[a] を書き換える前に読む *)
            Z4 := VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0;
            Z4 := Z4 * 52 + 6012;
            VMTEMP32BL := INT_TO_DINT(D0Z4);   (* 組の数 *)
          ELSE
            (* スロットの見出し。R[a] を書き換える前に読む *)
            Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
            Z4 := Z4 * 52 + 6012;
            VMTEMP32BL := INT_TO_DINT(D0Z4);   (* 要素数 *)
            IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 7 THEN
              (* 文字列は文字数を返す。バイト数ではない *)
              VMSTRTARGET := 32767;   (* 数えるだけ *)
              (* 文字の切れ目を先頭から数える。バイト列は 1 回だけなめる *)
              VMSTRLIMIT := D0Z4;   (* バイト数 *)
              VMSTRCOUNT := 0;
              VMSTRSKIP := 0;
              VMSTRFOUND := VMSTRLIMIT;   (* 見つからなければバイト数のまま *)
              VMSTRFOUNDEND := VMSTRLIMIT;
              IF VMSTRLIMIT > 0 THEN
                Z6 := VMSTRLIMIT;
                Z6 := Z6 - 1;
                FOR VMSTRINDEX := 0 TO Z6 DO
                  Z8 := VMSTRINDEX / 2;
                  Z7 := Z8 + Z4 + 4;
                  Z7 := D0Z7;
                  Z8 := Z7 / 256;
                  Z7 := Z7 - Z8 * 256;
                  IF Z7 < 0 THEN
                    Z7 := Z7 + 256;
                    Z8 := Z8 - 1;
                  END_IF;
                  IF Z8 < 0 THEN
                    Z8 := Z8 + 256;
                  END_IF;
                  IF VMSTRINDEX - (VMSTRINDEX / 2) * 2 = 0 THEN
                    Z7 := Z8;   (* 偶数の位置は上位バイト *)
                  END_IF;
                  (* この位置が文字の先頭かどうか *)
                  VMSTRFLAG := 1;
                  IF VMSTRENCODING = 0 THEN
                    (* 継続バイト (10xxxxxx) は文字の途中 *)
                    IF (Z7 >= 128) AND (Z7 < 192) THEN
                      VMSTRFLAG := 0;
                    END_IF;
                  ELSIF VMSTRENCODING = 1 THEN
                    IF VMSTRSKIP = 1 THEN
                      (* 先導バイトの次は後続バイト *)
                      VMSTRFLAG := 0;
                      VMSTRSKIP := 0;
                    ELSE
                      (* 先導バイト (0x81-0x9F, 0xE0-0xEF) なら次のバイトは後続 *)
                      IF (Z7 >= 129) AND (Z7 <= 159) THEN
                        VMSTRSKIP := 1;
                      END_IF;
                      IF (Z7 >= 224) AND (Z7 <= 239) THEN
                        VMSTRSKIP := 1;
                      END_IF;
                    END_IF;
                  END_IF;
                  (* ASCII はどのバイトも文字の先頭なので何も見ない *)
                  IF VMSTRFLAG = 1 THEN
                    IF VMSTRTARGET <= 96 THEN
                      (* 探している文字なら位置を控える。次の切れ目がその文字の終わり *)
                      IF VMSTRCOUNT = VMSTRTARGET THEN
                        VMSTRFOUND := VMSTRINDEX;
                      END_IF;
                      Z7 := VMSTRTARGET + 1;
                      IF VMSTRCOUNT = Z7 THEN
                        VMSTRFOUNDEND := VMSTRINDEX;
                      END_IF;
                    END_IF;
                    VMSTRCOUNT := VMSTRCOUNT + 1;
                  END_IF;
                END_FOR;
              END_IF;
              VMTEMP32BL := INT_TO_DINT(VMSTRCOUNT);
            END_IF;
          END_IF;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMTEMP32BL;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
        ELSIF Z5 = 19 THEN
          (* empty? *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 9 THEN
            (* 鍵の配列の見出し。R[a] を書き換える前に読む *)
            Z4 := VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0;
            Z4 := Z4 * 52 + 6012;
            VMTEMP32BL := INT_TO_DINT(D0Z4);   (* 組の数 *)
          ELSE
            (* スロットの見出し。R[a] を書き換える前に読む *)
            Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
            Z4 := Z4 * 52 + 6012;
            VMTEMP32BL := INT_TO_DINT(D0Z4);   (* 要素数 *)
          END_IF;
          IF VMTEMP32BL = 0 THEN
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
          END_IF;
        ELSIF Z5 = 20 THEN
          (* << *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 4 THEN
            IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG <> 4 THEN
              VMSTATUS := 3;
              VMERROR := 4;
              EXIT;
            END_IF;
            IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG <> 4 THEN
              VMSTATUS := 3;
              VMERROR := 4;
              EXIT;
            END_IF;
            VMTEMP32BL := VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM;   (* 桁数 *)
            IF VMTEMP32BL < 0 THEN
              (* 桁数が負なら向きが逆 (Ruby と同じ) *)
              VMTEMP32BL := 0 - VMTEMP32BL;
              IF VMTEMP32BL >= 32 THEN
                (* 全部ずれる。左は 0、右は符号で埋まる *)
                IF VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM < 0 THEN
                  VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := -1;
                ELSE
                  VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
                END_IF;
              ELSE
                IF VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM < 0 THEN
                  (* 負は反転して正にしてからずらし、戻す。符号が保たれる *)
                  VMTEMP32L := -(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM);
                  VMTEMP32L := VMTEMP32L - 1;   (* ~x = -x - 1 *)
                  IF VMTEMP32BL >= 16 THEN
                    VMTEMP32L := VMTEMP32L / 65536;
                    VMTEMP32BL := VMTEMP32BL - 16;
                  END_IF;
                  IF VMTEMP32BL >= 8 THEN
                    VMTEMP32L := VMTEMP32L / 256;
                    VMTEMP32BL := VMTEMP32BL - 8;
                  END_IF;
                  IF VMTEMP32BL >= 4 THEN
                    VMTEMP32L := VMTEMP32L / 16;
                    VMTEMP32BL := VMTEMP32BL - 4;
                  END_IF;
                  IF VMTEMP32BL >= 2 THEN
                    VMTEMP32L := VMTEMP32L / 4;
                    VMTEMP32BL := VMTEMP32BL - 2;
                  END_IF;
                  IF VMTEMP32BL >= 1 THEN
                    VMTEMP32L := VMTEMP32L / 2;
                  END_IF;
                  VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := -(VMTEMP32L);
                  VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM - 1;   (* ~x = -x - 1 *)
                ELSE
                  IF VMTEMP32BL >= 16 THEN
                    VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM / 65536;
                    VMTEMP32BL := VMTEMP32BL - 16;
                  END_IF;
                  IF VMTEMP32BL >= 8 THEN
                    VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM / 256;
                    VMTEMP32BL := VMTEMP32BL - 8;
                  END_IF;
                  IF VMTEMP32BL >= 4 THEN
                    VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM / 16;
                    VMTEMP32BL := VMTEMP32BL - 4;
                  END_IF;
                  IF VMTEMP32BL >= 2 THEN
                    VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM / 4;
                    VMTEMP32BL := VMTEMP32BL - 2;
                  END_IF;
                  IF VMTEMP32BL >= 1 THEN
                    VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM / 2;
                  END_IF;
                END_IF;
              END_IF;
            ELSE
              IF VMTEMP32BL >= 32 THEN
                (* 全部ずれる。左は 0、右は符号で埋まる *)
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
              ELSE
                IF VMTEMP32BL >= 16 THEN
                  VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM * 65536;
                  VMTEMP32BL := VMTEMP32BL - 16;
                END_IF;
                IF VMTEMP32BL >= 8 THEN
                  VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM * 256;
                  VMTEMP32BL := VMTEMP32BL - 8;
                END_IF;
                IF VMTEMP32BL >= 4 THEN
                  VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM * 16;
                  VMTEMP32BL := VMTEMP32BL - 4;
                END_IF;
                IF VMTEMP32BL >= 2 THEN
                  VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM * 4;
                  VMTEMP32BL := VMTEMP32BL - 2;
                END_IF;
                IF VMTEMP32BL >= 1 THEN
                  VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM * 2;
                END_IF;
              END_IF;
            END_IF;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          ELSIF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 7 THEN
            (* 文字列は中身を継ぎ足す *)
            IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG <> 7 THEN
              VMSTATUS := 3;
              VMERROR := 4;
              EXIT;
            END_IF;
            Z3 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
            Z3 := Z3 * 52 + 6012;
            Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM));
            Z4 := Z4 * 52 + 6012;
            VMTEMP32L := INT_TO_DINT(D0Z3);
            VMTEMP32BL := INT_TO_DINT(D0Z4);
            (* 1 スロットに収まること *)
            Z5 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L)) + WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
            IF Z5 > 96 THEN
              VMSTATUS := 3;
              VMERROR := 10;
              EXIT;
            END_IF;
            IF VMTEMP32BL > 0 THEN
              Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
              Z6 := Z6 - 1;
              FOR Z5 := 0 TO Z6 DO
                (* 継ぎ足す元のバイトを 1 つ取り出す *)
                Z7 := Z5 / 2;
                Z8 := Z7 + Z4 + 4;
                Z8 := D0Z8;
                Z7 := Z7 * 2;
                IF Z5 = Z7 THEN
                  (* 偶数の位置は上位バイト *)
                  VMDISPATCH := Z8 / 256;
                  Z8 := Z8 - VMDISPATCH * 256;
                  IF Z8 < 0 THEN
                    VMDISPATCH := VMDISPATCH - 1;
                  END_IF;
                  IF VMDISPATCH < 0 THEN
                    VMDISPATCH := VMDISPATCH + 256;
                  END_IF;
                  Z8 := VMDISPATCH;
                ELSE
                  (* 奇数の位置は下位バイト *)
                  Z7 := Z8 / 256;
                  Z8 := Z8 - Z7 * 256;
                  IF Z8 < 0 THEN
                    Z8 := Z8 + 256;
                  END_IF;
                END_IF;
                (* 書き先の位置 (継ぎ足す先の長さ + 何バイト目か) *)
                VMSTRTEMP := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L)) + Z5;
                Z7 := VMSTRTEMP;
                Z7 := Z7 / 2;
                Z7 := Z7 + Z3 + 4;
                VMSTRLIMIT := VMSTRTEMP / 2;
                VMSTRLIMIT := VMSTRLIMIT * 2;
                IF VMSTRTEMP = VMSTRLIMIT THEN
                  (* 偶数。下位バイトは 0 にしておく (次のバイトか詰め物が入る) *)
                  D0Z7 := Z8 * 256;
                ELSE
                  (* 奇数。上位バイトを残して下位に入れる *)
                  VMSTRLIMIT := D0Z7;
                  VMDISPATCH := VMSTRLIMIT / 256;
                  VMSTRLIMIT := VMSTRLIMIT - VMDISPATCH * 256;
                  IF VMSTRLIMIT < 0 THEN
                    VMDISPATCH := VMDISPATCH - 1;
                  END_IF;
                  IF VMDISPATCH < 0 THEN
                    VMDISPATCH := VMDISPATCH + 256;
                  END_IF;
                  VMSTRLIMIT := VMDISPATCH;
                  D0Z7 := VMSTRLIMIT * 256 + Z8;
                END_IF;
              END_FOR;
            END_IF;
            (* 長さを更新する *)
            VMTEMP32L := VMTEMP32L + VMTEMP32BL;
            D0Z3 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
          ELSIF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 8 THEN
            (* スロットの見出し。R[a] を書き換える前に読む *)
            Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
            Z4 := Z4 * 52 + 6012;
            VMTEMP32BL := INT_TO_DINT(D0Z4);   (* 要素数 *)
            IF VMTEMP32BL >= 12 THEN
              (* 1 スロットの容量がいっぱい *)
              VMSTATUS := 3;
              VMERROR := 10;
              EXIT;
            END_IF;
            (* 末尾に足して要素数を 1 増やす *)
            VMTEMP32L := VMTEMP32BL;
            Z5 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            Z5 := Z5 * 4 + Z4 + 4;
            VMSLOT[(Z5 - 4000) / 4].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM;
            VMSLOT[(Z5 - 4000) / 4].SLTAG := VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG;
            Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
            D0Z4 := Z6 + 1;
          ELSE
            (* 実数とシンボルは区分の範囲に入ってしまうのでここで弾く *)
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
        ELSIF Z5 = 22 THEN
          (* push *)
          (* スロットの見出し。R[a] を書き換える前に読む *)
          Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
          Z4 := Z4 * 52 + 6012;
          VMTEMP32BL := INT_TO_DINT(D0Z4);   (* 要素数 *)
          IF VMTEMP32BL >= 12 THEN
            (* 1 スロットの容量がいっぱい *)
            VMSTATUS := 3;
            VMERROR := 10;
            EXIT;
          END_IF;
          (* 末尾に足して要素数を 1 増やす *)
          VMTEMP32L := VMTEMP32BL;
          Z5 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
          Z5 := Z5 * 4 + Z4 + 4;
          VMSLOT[(Z5 - 4000) / 4].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM;
          VMSLOT[(Z5 - 4000) / 4].SLTAG := VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG;
          Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
          D0Z4 := Z6 + 1;
        ELSIF Z5 = 23 THEN
          (* key? *)
          (* 鍵の配列の見出し。R[a] を書き換える前に読む *)
          Z4 := VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0;
          Z4 := Z4 * 52 + 6012;
          VMTEMP32BL := INT_TO_DINT(D0Z4);   (* 組の数 *)
          (* 鍵を先頭から探す。一致は型と値の両方 (Ruby の eql? と同じ) *)
          VMTEMP32L := -1;
          IF VMTEMP32BL > 0 THEN
            Z8 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
            Z8 := Z8 - 1;
            FOR Z6 := 0 TO Z8 DO
              IF VMTEMP32L < 0 THEN
                (* 最初に一致したものを採る *)
                Z7 := Z6 * 4 + Z4 + 4;
                IF VMSLOT[(Z7 - 4000) / 4].SLTAG = VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG THEN
                  IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 7 THEN
                    (* 文字列の鍵は中身で照合する。スロットが違っても同じ鍵 *)
                    (* 文字列は中身で比べる。スロット番号ではない *)
                    (* Z3 を借りる。返すまでの間に呼ぶ側の値を壊さないため *)
                    VMSTRSAVEDZ := Z3;
                    VMSTRFLAG := 0;
                    Z3 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[(Z7 - 4000) / 4].SLNUM));
                    Z3 := Z3 * 52 + 6012;
                    VMSTRTEMP := D0Z3;   (* バイト数 *)
                    Z3 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM));
                    Z3 := Z3 * 52 + 6012;
                    IF VMSTRTEMP = D0Z3 THEN
                      (* バイト数が同じ。ここから中身を見る *)
                      VMSTRFLAG := 1;
                      VMSTRLIMIT := VMSTRTEMP + 1;
                      VMSTRLIMIT := VMSTRLIMIT / 2;   (* ワード数 *)
                      IF VMSTRLIMIT > 0 THEN
                        VMSTRLIMIT := VMSTRLIMIT - 1;
                        FOR VMSTRINDEX := 0 TO VMSTRLIMIT DO
                          Z3 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[(Z7 - 4000) / 4].SLNUM));
                          Z3 := Z3 * 52 + 6012;
                          Z3 := VMSTRINDEX + Z3 + 4;
                          VMSTRTEMP := D0Z3;
                          Z3 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM));
                          Z3 := Z3 * 52 + 6012;
                          Z3 := VMSTRINDEX + Z3 + 4;
                          IF VMSTRTEMP <> D0Z3 THEN
                            VMSTRFLAG := 0;
                          END_IF;
                        END_FOR;
                      END_IF;
                    END_IF;
                    (* 借りた Z3 を返す *)
                    Z3 := VMSTRSAVEDZ;
                    IF VMSTRFLAG = 1 THEN
                      VMTEMP32L := INT_TO_DINT(Z6);
                    END_IF;
                  ELSE
                    IF VMSLOT[(Z7 - 4000) / 4].SLNUM = VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
                      VMTEMP32L := INT_TO_DINT(Z6);
                    END_IF;
                  END_IF;
                END_IF;
              END_IF;
            END_FOR;
          END_IF;
          IF VMTEMP32L < 0 THEN
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
          END_IF;
        ELSIF Z5 = 24 THEN
          (* keys *)
          (* プールの空きスロットを決める *)
          IF VMARRAYSP >= 32 THEN
            (* 順に渡すぶんは尽きた。前の走査が残した空き表から配る *)
            (* 空き表から配る。32 なら尽きた印 *)
            VMW3677 := 32;
            (* アドレスを載せる Z を 1 本借りる *)
            VMW3681 := Z6;
            (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
            IF VMW3687 < 32 THEN
              FOR VMW3676 := VMW3687 TO 31 DO
                (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                Z6 := VMW3676 * 52 + 6012;
                (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                  VMW3677 := VMW3676;
                END_IF;
              END_FOR;
            END_IF;
            (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
            VMW3687 := VMW3677 + 1;
            (* 借りた Z を返す *)
            Z6 := VMW3681;
            IF VMW3677 >= 32 THEN
              (* 空き表も尽きた。**ここで初めて走査する** *)
              (* --- 回収 (使い切ったときだけ走る) --- *)
              (* アドレスを載せる Z を 2 本借りる。確保の場所ごとに空きが違う *)
              VMW3681 := Z6;
              VMW3682 := Z7;
              (* 印と走査済みを消す *)
              FOR VMW3676 := 0 TO 31 DO
                Z6 := VMW3676 * 52 + 6012;
                D1Z6 := 0;
                D2Z6 := 0;
              END_FOR;
              (* ルート。レジスタ全 80 個と汎用グローバル 300 個 *)
              (* **窓ではなく物理的な全レジスタ。** 外側のフレームの値も生きている *)
              FOR VMW3676 := 0 TO 379 DO
                IF VMW3676 < 80 THEN
                  Z7 := VMW3676 * 4 + 4076;
                ELSE
                  Z7 := (VMW3676 - 80) * 4 + 4812;
                END_IF;
                VMW3678 := D0Z7;
                IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                  IF VMW3678 = 9 THEN
                    (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                    (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                    Z6 := (D1Z7) * 52 + 6012;
                    IF D1Z6 = 0 THEN
                      D1Z6 := 8;
                      VMW3680 := 1;
                    END_IF;
                    Z6 := (D2Z7) * 52 + 6012;
                    IF D1Z6 = 0 THEN
                      D1Z6 := 8;
                      VMW3680 := 1;
                    END_IF;
                  ELSIF VMW3678 = 10 THEN
                    (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                    IF D1Z7 > 0 THEN
                      Z6 := (D1Z7 - 1) * 52 + 6012;
                      IF D1Z6 = 0 THEN
                        D1Z6 := 10;
                        VMW3680 := 1;
                      END_IF;
                    END_IF;
                  ELSE
                    (* 文字列と配列。値がそのままスロット番号 *)
                    Z6 := (D1Z7) * 52 + 6012;
                    IF D1Z6 = 0 THEN
                      D1Z6 := VMW3678;
                      VMW3680 := 1;
                    END_IF;
                  END_IF;
                END_IF;
              END_FOR;
              (* 確保してレジスタへ書くまでのスロット。**まだどこからも届かない** *)
              (* 1 つの命令で 2 つ取るところ (ハッシュ) で要る。0 なら無し *)
              IF VMW3679 > 0 THEN
                Z6 := (VMW3679 - 1) * 52 + 6012;
                IF D1Z6 = 0 THEN
                  D1Z6 := 8;
                  VMW3680 := 1;
                END_IF;
              END_IF;
              (* 到達性を伝播する。印の付いたスロットの中身も辿る *)
              (* **印が増えなくなったら空回りします。** 最悪 32 周 *)
              (* **BREAK は使いません。** 命令ループの BREAK と違って内側の FOR を *)
              (* 抜けるだけですが、エラーの BREAK と見分けが付かなくなります *)
              (* ルート走査で印が付いているので 1 周は回す *)
              VMW3680 := 1;
              FOR VMW3683 := 0 TO 31 DO
                IF VMW3680 <> 0 THEN
                  VMW3680 := 0;
                  FOR VMW3676 := 0 TO 31 DO
                    Z6 := VMW3676 * 52 + 6012;
                    (* 見出しのアドレスを覚える。印を付けるときに Z6 が壊れる *)
                    VMW3684 := Z6;
                    VMW3678 := D1Z6;
                    IF VMW3678 <> 0 THEN
                      IF D2Z6 = 0 THEN
                        D2Z6 := 1;
                        (* 文字列の中身はバイト列。辿らない *)
                        IF VMW3678 <> 7 THEN
                          IF VMW3678 = 10 THEN
                            (* インスタンス変数は容量いっぱい使う *)
                            VMW3686 := 12;
                          ELSE
                            (* 配列は要素数まで *)
                            VMW3686 := D0Z6;
                          END_IF;
                          (* **要素数 0 では 1 つも見ない。** 書いていない要素を値スロットと *)
                          (* して読むと、前に入っていた文字列のバイト列が型タグに見え、 *)
                          (* プールの外へ印を書きに行くことがある *)
                          (* 符号なしなので 0 - 1 が 65535 になるのも同じ理由で避ける *)
                          IF VMW3686 > 0 THEN
                            VMW3686 := VMW3686 - 1;
                            (* 要素は値スロットの並び。ルートと同じ手で印を付ける *)
                            FOR VMW3685 := 0 TO VMW3686 DO
                              Z7 := VMW3684 + 4 + VMW3685 * 4;
                              VMW3678 := D0Z7;
                              IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                                IF VMW3678 = 9 THEN
                                  (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                                  (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                                  Z6 := (D1Z7) * 52 + 6012;
                                  IF D1Z6 = 0 THEN
                                    D1Z6 := 8;
                                    VMW3680 := 1;
                                  END_IF;
                                  Z6 := (D2Z7) * 52 + 6012;
                                  IF D1Z6 = 0 THEN
                                    D1Z6 := 8;
                                    VMW3680 := 1;
                                  END_IF;
                                ELSIF VMW3678 = 10 THEN
                                  (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                                  IF D1Z7 > 0 THEN
                                    Z6 := (D1Z7 - 1) * 52 + 6012;
                                    IF D1Z6 = 0 THEN
                                      D1Z6 := 10;
                                      VMW3680 := 1;
                                    END_IF;
                                  END_IF;
                                ELSE
                                  (* 文字列と配列。値がそのままスロット番号 *)
                                  Z6 := (D1Z7) * 52 + 6012;
                                  IF D1Z6 = 0 THEN
                                    D1Z6 := VMW3678;
                                    VMW3680 := 1;
                                  END_IF;
                                END_IF;
                              END_IF;
                            END_FOR;
                          END_IF;
                        END_IF;
                      END_IF;
                    END_IF;
                  END_FOR;
                END_IF;
              END_FOR;
              (* **印はここから空き表になる。** しおりを先頭へ戻す *)
              VMW3687 := 0;
              (* 借りた Z を返す *)
              Z6 := VMW3681;
              Z7 := VMW3682;
              (* 空き表から配る。32 なら尽きた印 *)
              VMW3677 := 32;
              (* アドレスを載せる Z を 1 本借りる *)
              VMW3681 := Z6;
              (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
              IF VMW3687 < 32 THEN
                FOR VMW3676 := VMW3687 TO 31 DO
                  (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                  Z6 := VMW3676 * 52 + 6012;
                  (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                  IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                    VMW3677 := VMW3676;
                  END_IF;
                END_FOR;
              END_IF;
              (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
              VMW3687 := VMW3677 + 1;
              (* 借りた Z を返す *)
              Z6 := VMW3681;
              IF VMW3677 >= 32 THEN
                (* 全スロットが生きている。回収しても足りない *)
                VMSTATUS := 3;
                VMERROR := 10;
                EXIT;
              END_IF;
            END_IF;
          ELSE
            (* まだ順に渡せる *)
            VMW3677 := VMARRAYSP;
          END_IF;
          (* 鍵の配列の見出し。R[a] を書き換える前に読む *)
          Z4 := VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0;
          Z4 := Z4 * 52 + 6012;
          VMTEMP32BL := INT_TO_DINT(D0Z4);   (* 組の数 *)
          Z5 := VMSLOTW[VMREGSLOT + VMOPERANDA].SLW1;   (* 値の配列 *)
          Z5 := Z5 * 52 + 6012;
          (* 新しいスロットの見出し。組の数がそのまま要素数になる *)
          Z2 := VMW3677 * 52 + 6012;
          D0Z2 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
          (* 写す。組の数 0 (空ハッシュ) では引き算もしない *)
          IF VMTEMP32BL > 0 THEN
            Z8 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
            Z8 := Z8 - 1;
            FOR Z6 := 0 TO Z8 DO
              Z7 := Z6 * 4 + Z4 + 4;
              Z3 := Z6 * 4 + Z2 + 4;
              VMSLOT[(Z3 - 4000) / 4].SLNUM := VMSLOT[(Z7 - 4000) / 4].SLNUM;
              VMSLOT[(Z3 - 4000) / 4].SLTAG := VMSLOT[(Z7 - 4000) / 4].SLTAG;
            END_FOR;
          END_IF;
          (* R[a] はハッシュから配列に変わる。値ワードを 32 ビットで書くので *)
          (* 上位に入っていた値の配列のスロット番号も消える *)
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(VMW3677);   (* スロット番号 *)
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 8;
          (* 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない *)
          IF VMW3677 = VMARRAYSP THEN
            VMARRAYSP := VMARRAYSP + 1;
          END_IF;
        ELSIF Z5 = 25 THEN
          (* values *)
          (* プールの空きスロットを決める *)
          IF VMARRAYSP >= 32 THEN
            (* 順に渡すぶんは尽きた。前の走査が残した空き表から配る *)
            (* 空き表から配る。32 なら尽きた印 *)
            VMW3677 := 32;
            (* アドレスを載せる Z を 1 本借りる *)
            VMW3681 := Z6;
            (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
            IF VMW3687 < 32 THEN
              FOR VMW3676 := VMW3687 TO 31 DO
                (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                Z6 := VMW3676 * 52 + 6012;
                (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                  VMW3677 := VMW3676;
                END_IF;
              END_FOR;
            END_IF;
            (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
            VMW3687 := VMW3677 + 1;
            (* 借りた Z を返す *)
            Z6 := VMW3681;
            IF VMW3677 >= 32 THEN
              (* 空き表も尽きた。**ここで初めて走査する** *)
              (* --- 回収 (使い切ったときだけ走る) --- *)
              (* アドレスを載せる Z を 2 本借りる。確保の場所ごとに空きが違う *)
              VMW3681 := Z6;
              VMW3682 := Z7;
              (* 印と走査済みを消す *)
              FOR VMW3676 := 0 TO 31 DO
                Z6 := VMW3676 * 52 + 6012;
                D1Z6 := 0;
                D2Z6 := 0;
              END_FOR;
              (* ルート。レジスタ全 80 個と汎用グローバル 300 個 *)
              (* **窓ではなく物理的な全レジスタ。** 外側のフレームの値も生きている *)
              FOR VMW3676 := 0 TO 379 DO
                IF VMW3676 < 80 THEN
                  Z7 := VMW3676 * 4 + 4076;
                ELSE
                  Z7 := (VMW3676 - 80) * 4 + 4812;
                END_IF;
                VMW3678 := D0Z7;
                IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                  IF VMW3678 = 9 THEN
                    (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                    (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                    Z6 := (D1Z7) * 52 + 6012;
                    IF D1Z6 = 0 THEN
                      D1Z6 := 8;
                      VMW3680 := 1;
                    END_IF;
                    Z6 := (D2Z7) * 52 + 6012;
                    IF D1Z6 = 0 THEN
                      D1Z6 := 8;
                      VMW3680 := 1;
                    END_IF;
                  ELSIF VMW3678 = 10 THEN
                    (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                    IF D1Z7 > 0 THEN
                      Z6 := (D1Z7 - 1) * 52 + 6012;
                      IF D1Z6 = 0 THEN
                        D1Z6 := 10;
                        VMW3680 := 1;
                      END_IF;
                    END_IF;
                  ELSE
                    (* 文字列と配列。値がそのままスロット番号 *)
                    Z6 := (D1Z7) * 52 + 6012;
                    IF D1Z6 = 0 THEN
                      D1Z6 := VMW3678;
                      VMW3680 := 1;
                    END_IF;
                  END_IF;
                END_IF;
              END_FOR;
              (* 確保してレジスタへ書くまでのスロット。**まだどこからも届かない** *)
              (* 1 つの命令で 2 つ取るところ (ハッシュ) で要る。0 なら無し *)
              IF VMW3679 > 0 THEN
                Z6 := (VMW3679 - 1) * 52 + 6012;
                IF D1Z6 = 0 THEN
                  D1Z6 := 8;
                  VMW3680 := 1;
                END_IF;
              END_IF;
              (* 到達性を伝播する。印の付いたスロットの中身も辿る *)
              (* **印が増えなくなったら空回りします。** 最悪 32 周 *)
              (* **BREAK は使いません。** 命令ループの BREAK と違って内側の FOR を *)
              (* 抜けるだけですが、エラーの BREAK と見分けが付かなくなります *)
              (* ルート走査で印が付いているので 1 周は回す *)
              VMW3680 := 1;
              FOR VMW3683 := 0 TO 31 DO
                IF VMW3680 <> 0 THEN
                  VMW3680 := 0;
                  FOR VMW3676 := 0 TO 31 DO
                    Z6 := VMW3676 * 52 + 6012;
                    (* 見出しのアドレスを覚える。印を付けるときに Z6 が壊れる *)
                    VMW3684 := Z6;
                    VMW3678 := D1Z6;
                    IF VMW3678 <> 0 THEN
                      IF D2Z6 = 0 THEN
                        D2Z6 := 1;
                        (* 文字列の中身はバイト列。辿らない *)
                        IF VMW3678 <> 7 THEN
                          IF VMW3678 = 10 THEN
                            (* インスタンス変数は容量いっぱい使う *)
                            VMW3686 := 12;
                          ELSE
                            (* 配列は要素数まで *)
                            VMW3686 := D0Z6;
                          END_IF;
                          (* **要素数 0 では 1 つも見ない。** 書いていない要素を値スロットと *)
                          (* して読むと、前に入っていた文字列のバイト列が型タグに見え、 *)
                          (* プールの外へ印を書きに行くことがある *)
                          (* 符号なしなので 0 - 1 が 65535 になるのも同じ理由で避ける *)
                          IF VMW3686 > 0 THEN
                            VMW3686 := VMW3686 - 1;
                            (* 要素は値スロットの並び。ルートと同じ手で印を付ける *)
                            FOR VMW3685 := 0 TO VMW3686 DO
                              Z7 := VMW3684 + 4 + VMW3685 * 4;
                              VMW3678 := D0Z7;
                              IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                                IF VMW3678 = 9 THEN
                                  (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                                  (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                                  Z6 := (D1Z7) * 52 + 6012;
                                  IF D1Z6 = 0 THEN
                                    D1Z6 := 8;
                                    VMW3680 := 1;
                                  END_IF;
                                  Z6 := (D2Z7) * 52 + 6012;
                                  IF D1Z6 = 0 THEN
                                    D1Z6 := 8;
                                    VMW3680 := 1;
                                  END_IF;
                                ELSIF VMW3678 = 10 THEN
                                  (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                                  IF D1Z7 > 0 THEN
                                    Z6 := (D1Z7 - 1) * 52 + 6012;
                                    IF D1Z6 = 0 THEN
                                      D1Z6 := 10;
                                      VMW3680 := 1;
                                    END_IF;
                                  END_IF;
                                ELSE
                                  (* 文字列と配列。値がそのままスロット番号 *)
                                  Z6 := (D1Z7) * 52 + 6012;
                                  IF D1Z6 = 0 THEN
                                    D1Z6 := VMW3678;
                                    VMW3680 := 1;
                                  END_IF;
                                END_IF;
                              END_IF;
                            END_FOR;
                          END_IF;
                        END_IF;
                      END_IF;
                    END_IF;
                  END_FOR;
                END_IF;
              END_FOR;
              (* **印はここから空き表になる。** しおりを先頭へ戻す *)
              VMW3687 := 0;
              (* 借りた Z を返す *)
              Z6 := VMW3681;
              Z7 := VMW3682;
              (* 空き表から配る。32 なら尽きた印 *)
              VMW3677 := 32;
              (* アドレスを載せる Z を 1 本借りる *)
              VMW3681 := Z6;
              (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
              IF VMW3687 < 32 THEN
                FOR VMW3676 := VMW3687 TO 31 DO
                  (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                  Z6 := VMW3676 * 52 + 6012;
                  (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                  IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                    VMW3677 := VMW3676;
                  END_IF;
                END_FOR;
              END_IF;
              (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
              VMW3687 := VMW3677 + 1;
              (* 借りた Z を返す *)
              Z6 := VMW3681;
              IF VMW3677 >= 32 THEN
                (* 全スロットが生きている。回収しても足りない *)
                VMSTATUS := 3;
                VMERROR := 10;
                EXIT;
              END_IF;
            END_IF;
          ELSE
            (* まだ順に渡せる *)
            VMW3677 := VMARRAYSP;
          END_IF;
          (* 鍵の配列の見出し。R[a] を書き換える前に読む *)
          Z4 := VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0;
          Z4 := Z4 * 52 + 6012;
          VMTEMP32BL := INT_TO_DINT(D0Z4);   (* 組の数 *)
          Z5 := VMSLOTW[VMREGSLOT + VMOPERANDA].SLW1;   (* 値の配列 *)
          Z5 := Z5 * 52 + 6012;
          (* 新しいスロットの見出し。組の数がそのまま要素数になる *)
          Z2 := VMW3677 * 52 + 6012;
          D0Z2 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
          (* 写す。組の数 0 (空ハッシュ) では引き算もしない *)
          IF VMTEMP32BL > 0 THEN
            Z8 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
            Z8 := Z8 - 1;
            FOR Z6 := 0 TO Z8 DO
              Z7 := Z6 * 4 + Z5 + 4;
              Z3 := Z6 * 4 + Z2 + 4;
              VMSLOT[(Z3 - 4000) / 4].SLNUM := VMSLOT[(Z7 - 4000) / 4].SLNUM;
              VMSLOT[(Z3 - 4000) / 4].SLTAG := VMSLOT[(Z7 - 4000) / 4].SLTAG;
            END_FOR;
          END_IF;
          (* R[a] はハッシュから配列に変わる。値ワードを 32 ビットで書くので *)
          (* 上位に入っていた値の配列のスロット番号も消える *)
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(VMW3677);   (* スロット番号 *)
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 8;
          (* 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない *)
          IF VMW3677 = VMARRAYSP THEN
            VMARRAYSP := VMARRAYSP + 1;
          END_IF;
        ELSIF Z5 = 26 THEN
          (* [] *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA + 2].SLTAG <> 4 THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
          IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG <> 4 THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
          (* デバイス参照から種別と幅を取り出す *)
          Z8 := VMSLOTW[VMREGSLOT + VMOPERANDA].SLW1 / 16;   (* アクセス幅 *)
          Z5 := VMSLOTW[VMREGSLOT + VMOPERANDA].SLW1 - Z8 * 16;   (* デバイス種別 *)
          (* 個別ビットは読めない。1 要素が何ビットか決まらない *)
          IF Z8 = 5 THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
          (* 生成コードが知っている種別か。知らない種別は FOR に入る前に弾く *)
          VMSTRCOUNT := 0;
          IF Z5 = 0 THEN
            VMSTRCOUNT := 1;
          END_IF;
          IF Z5 = 1 THEN
            VMSTRCOUNT := 1;
          END_IF;
          IF Z5 = 2 THEN
            VMSTRCOUNT := 1;
          END_IF;
          IF Z5 = 3 THEN
            VMSTRCOUNT := 1;
          END_IF;
          IF Z5 = 4 THEN
            VMSTRCOUNT := 1;
          END_IF;
          IF Z5 = 5 THEN
            VMSTRCOUNT := 1;
          END_IF;
          IF Z5 = 6 THEN
            VMSTRCOUNT := 1;
          END_IF;
          IF Z5 = 7 THEN
            VMSTRCOUNT := 1;
          END_IF;
          IF Z5 = 8 THEN
            VMSTRCOUNT := 1;
          END_IF;
          IF VMSTRCOUNT = 0 THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
          (* 刻み。幅のワード数、ビットデバイスならその 16 倍 *)
          VMSTRLIMIT := 1;
          IF Z8 = 2 THEN
            VMSTRLIMIT := 2;
          END_IF;
          IF Z8 = 3 THEN
            VMSTRLIMIT := 2;
          END_IF;
          IF Z8 = 4 THEN
            VMSTRLIMIT := 2;
          END_IF;
          IF Z5 > 3 THEN
            VMSTRLIMIT := VMSTRLIMIT * 16;
          END_IF;
          VMTEMP32BL := VMSLOT[VMREGSLOT + VMOPERANDA + 2].SLNUM;   (* 個数 *)
          VMSTRTEMP := VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0 + WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM));   (* 読み始め *)
          IF VMTEMP32BL < 0 THEN
            (* 個数が負なら nil (Ruby と同じ) *)
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 1;
          ELSE
            IF VMTEMP32BL > 12 THEN
              (* 1 スロットの容量を超える個数 *)
              VMSTATUS := 3;
              VMERROR := 10;
              EXIT;
            END_IF;
            (* プールの空きスロットを決める *)
            IF VMARRAYSP >= 32 THEN
              (* 順に渡すぶんは尽きた。前の走査が残した空き表から配る *)
              (* 空き表から配る。32 なら尽きた印 *)
              VMW3677 := 32;
              (* アドレスを載せる Z を 1 本借りる *)
              VMW3681 := Z6;
              (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
              IF VMW3687 < 32 THEN
                FOR VMW3676 := VMW3687 TO 31 DO
                  (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                  Z6 := VMW3676 * 52 + 6012;
                  (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                  IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                    VMW3677 := VMW3676;
                  END_IF;
                END_FOR;
              END_IF;
              (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
              VMW3687 := VMW3677 + 1;
              (* 借りた Z を返す *)
              Z6 := VMW3681;
              IF VMW3677 >= 32 THEN
                (* 空き表も尽きた。**ここで初めて走査する** *)
                (* --- 回収 (使い切ったときだけ走る) --- *)
                (* アドレスを載せる Z を 2 本借りる。確保の場所ごとに空きが違う *)
                VMW3681 := Z6;
                VMW3682 := Z7;
                (* 印と走査済みを消す *)
                FOR VMW3676 := 0 TO 31 DO
                  Z6 := VMW3676 * 52 + 6012;
                  D1Z6 := 0;
                  D2Z6 := 0;
                END_FOR;
                (* ルート。レジスタ全 80 個と汎用グローバル 300 個 *)
                (* **窓ではなく物理的な全レジスタ。** 外側のフレームの値も生きている *)
                FOR VMW3676 := 0 TO 379 DO
                  IF VMW3676 < 80 THEN
                    Z7 := VMW3676 * 4 + 4076;
                  ELSE
                    Z7 := (VMW3676 - 80) * 4 + 4812;
                  END_IF;
                  VMW3678 := D0Z7;
                  IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                    IF VMW3678 = 9 THEN
                      (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                      (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                      Z6 := (D1Z7) * 52 + 6012;
                      IF D1Z6 = 0 THEN
                        D1Z6 := 8;
                        VMW3680 := 1;
                      END_IF;
                      Z6 := (D2Z7) * 52 + 6012;
                      IF D1Z6 = 0 THEN
                        D1Z6 := 8;
                        VMW3680 := 1;
                      END_IF;
                    ELSIF VMW3678 = 10 THEN
                      (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                      IF D1Z7 > 0 THEN
                        Z6 := (D1Z7 - 1) * 52 + 6012;
                        IF D1Z6 = 0 THEN
                          D1Z6 := 10;
                          VMW3680 := 1;
                        END_IF;
                      END_IF;
                    ELSE
                      (* 文字列と配列。値がそのままスロット番号 *)
                      Z6 := (D1Z7) * 52 + 6012;
                      IF D1Z6 = 0 THEN
                        D1Z6 := VMW3678;
                        VMW3680 := 1;
                      END_IF;
                    END_IF;
                  END_IF;
                END_FOR;
                (* 確保してレジスタへ書くまでのスロット。**まだどこからも届かない** *)
                (* 1 つの命令で 2 つ取るところ (ハッシュ) で要る。0 なら無し *)
                IF VMW3679 > 0 THEN
                  Z6 := (VMW3679 - 1) * 52 + 6012;
                  IF D1Z6 = 0 THEN
                    D1Z6 := 8;
                    VMW3680 := 1;
                  END_IF;
                END_IF;
                (* 到達性を伝播する。印の付いたスロットの中身も辿る *)
                (* **印が増えなくなったら空回りします。** 最悪 32 周 *)
                (* **BREAK は使いません。** 命令ループの BREAK と違って内側の FOR を *)
                (* 抜けるだけですが、エラーの BREAK と見分けが付かなくなります *)
                (* ルート走査で印が付いているので 1 周は回す *)
                VMW3680 := 1;
                FOR VMW3683 := 0 TO 31 DO
                  IF VMW3680 <> 0 THEN
                    VMW3680 := 0;
                    FOR VMW3676 := 0 TO 31 DO
                      Z6 := VMW3676 * 52 + 6012;
                      (* 見出しのアドレスを覚える。印を付けるときに Z6 が壊れる *)
                      VMW3684 := Z6;
                      VMW3678 := D1Z6;
                      IF VMW3678 <> 0 THEN
                        IF D2Z6 = 0 THEN
                          D2Z6 := 1;
                          (* 文字列の中身はバイト列。辿らない *)
                          IF VMW3678 <> 7 THEN
                            IF VMW3678 = 10 THEN
                              (* インスタンス変数は容量いっぱい使う *)
                              VMW3686 := 12;
                            ELSE
                              (* 配列は要素数まで *)
                              VMW3686 := D0Z6;
                            END_IF;
                            (* **要素数 0 では 1 つも見ない。** 書いていない要素を値スロットと *)
                            (* して読むと、前に入っていた文字列のバイト列が型タグに見え、 *)
                            (* プールの外へ印を書きに行くことがある *)
                            (* 符号なしなので 0 - 1 が 65535 になるのも同じ理由で避ける *)
                            IF VMW3686 > 0 THEN
                              VMW3686 := VMW3686 - 1;
                              (* 要素は値スロットの並び。ルートと同じ手で印を付ける *)
                              FOR VMW3685 := 0 TO VMW3686 DO
                                Z7 := VMW3684 + 4 + VMW3685 * 4;
                                VMW3678 := D0Z7;
                                IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                                  IF VMW3678 = 9 THEN
                                    (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                                    (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                                    Z6 := (D1Z7) * 52 + 6012;
                                    IF D1Z6 = 0 THEN
                                      D1Z6 := 8;
                                      VMW3680 := 1;
                                    END_IF;
                                    Z6 := (D2Z7) * 52 + 6012;
                                    IF D1Z6 = 0 THEN
                                      D1Z6 := 8;
                                      VMW3680 := 1;
                                    END_IF;
                                  ELSIF VMW3678 = 10 THEN
                                    (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                                    IF D1Z7 > 0 THEN
                                      Z6 := (D1Z7 - 1) * 52 + 6012;
                                      IF D1Z6 = 0 THEN
                                        D1Z6 := 10;
                                        VMW3680 := 1;
                                      END_IF;
                                    END_IF;
                                  ELSE
                                    (* 文字列と配列。値がそのままスロット番号 *)
                                    Z6 := (D1Z7) * 52 + 6012;
                                    IF D1Z6 = 0 THEN
                                      D1Z6 := VMW3678;
                                      VMW3680 := 1;
                                    END_IF;
                                  END_IF;
                                END_IF;
                              END_FOR;
                            END_IF;
                          END_IF;
                        END_IF;
                      END_IF;
                    END_FOR;
                  END_IF;
                END_FOR;
                (* **印はここから空き表になる。** しおりを先頭へ戻す *)
                VMW3687 := 0;
                (* 借りた Z を返す *)
                Z6 := VMW3681;
                Z7 := VMW3682;
                (* 空き表から配る。32 なら尽きた印 *)
                VMW3677 := 32;
                (* アドレスを載せる Z を 1 本借りる *)
                VMW3681 := Z6;
                (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
                IF VMW3687 < 32 THEN
                  FOR VMW3676 := VMW3687 TO 31 DO
                    (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                    Z6 := VMW3676 * 52 + 6012;
                    (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                    IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                      VMW3677 := VMW3676;
                    END_IF;
                  END_FOR;
                END_IF;
                (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
                VMW3687 := VMW3677 + 1;
                (* 借りた Z を返す *)
                Z6 := VMW3681;
                IF VMW3677 >= 32 THEN
                  (* 全スロットが生きている。回収しても足りない *)
                  VMSTATUS := 3;
                  VMERROR := 10;
                  EXIT;
                END_IF;
              END_IF;
            ELSE
              (* まだ順に渡せる *)
              VMW3677 := VMARRAYSP;
            END_IF;
            Z4 := VMW3677 * 52 + 6012;
            D0Z4 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
            IF VMTEMP32BL > 0 THEN
              Z7 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
              Z7 := Z7 - 1;
              FOR VMSTRINDEX := 0 TO Z7 DO
                Z6 := VMSTRINDEX * VMSTRLIMIT + VMSTRTEMP;   (* 読み先 *)
                Z3 := VMSTRINDEX * 4 + Z4 + 4;
                (* デバイスタイプ別読み取り *)
                (* ワードデバイス (EM, DM, ZF): Z8 (access_type) で幅を選ぶ *)
                (*   2=.L(32bit符号付き) *)
                (*   1=.U(16bit符号なし) *)
                (*   3=.D(32bit符号なし) *)
                (*   4=.F(実数) *)
                (*   それ以外=.S(16bit符号付き/既定) *)
                (* ビットデバイス (M, L, B, X, Y): ON→true, OFF→false *)
                (*   整数の 1/0 ではなく真偽値。0 は Ruby では真なので、 *)
                (*   整数にすると if $MR10 が常に成立してしまう *)
                IF Z5 = 0 THEN
                  IF Z8 = 2 THEN
                    VMTEMP32 := D0Z6;
                    VMTEMP32HI := D1Z6;
                    VMSLOT[(Z3 - 4000) / 4].SLNUM := VMTEMP32L;
                    VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                  ELSIF Z8 = 1 THEN
                    VMTEMP32L := INT_TO_DINT(D0Z6);
                    IF VMTEMP32L < 0 THEN
                      VMTEMP32L := VMTEMP32L + 65536;
                    END_IF;
                    VMSLOT[(Z3 - 4000) / 4].SLNUM := VMTEMP32L;
                    VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                  ELSIF Z8 = 3 THEN
                    VMTEMP32 := D0Z6;
                    VMTEMP32HI := D1Z6;
                    VMSLOT[(Z3 - 4000) / 4].SLNUM := VMTEMP32L;
                    VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                  ELSIF Z8 = 4 THEN
                    VMTEMP32 := D0Z6;
                    VMTEMP32HI := D1Z6;
                    VMSLOTF[(Z3 - 4000) / 4].SLNUM := VMTEMP32F;
                    VMSLOT[(Z3 - 4000) / 4].SLTAG := 5;
                  ELSE
                    VMSLOT[(Z3 - 4000) / 4].SLNUM := INT_TO_DINT(D0Z6);
                    VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                  END_IF;
                ELSIF Z5 = 1 THEN
                  IF Z8 = 2 THEN
                    VMTEMP32 := W0Z6;
                    VMTEMP32HI := W1Z6;
                    VMSLOT[(Z3 - 4000) / 4].SLNUM := VMTEMP32L;
                    VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                  ELSIF Z8 = 1 THEN
                    VMTEMP32L := INT_TO_DINT(W0Z6);
                    IF VMTEMP32L < 0 THEN
                      VMTEMP32L := VMTEMP32L + 65536;
                    END_IF;
                    VMSLOT[(Z3 - 4000) / 4].SLNUM := VMTEMP32L;
                    VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                  ELSIF Z8 = 3 THEN
                    VMTEMP32 := W0Z6;
                    VMTEMP32HI := W1Z6;
                    VMSLOT[(Z3 - 4000) / 4].SLNUM := VMTEMP32L;
                    VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                  ELSIF Z8 = 4 THEN
                    VMTEMP32 := W0Z6;
                    VMTEMP32HI := W1Z6;
                    VMSLOTF[(Z3 - 4000) / 4].SLNUM := VMTEMP32F;
                    VMSLOT[(Z3 - 4000) / 4].SLTAG := 5;
                  ELSE
                    VMSLOT[(Z3 - 4000) / 4].SLNUM := INT_TO_DINT(W0Z6);
                    VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                  END_IF;
                ELSIF Z5 = 2 THEN
                  IF Z8 = 2 THEN
                    VMTEMP32 := R0Z6;
                    VMTEMP32HI := R1Z6;
                    VMSLOT[(Z3 - 4000) / 4].SLNUM := VMTEMP32L;
                    VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                  ELSIF Z8 = 1 THEN
                    VMTEMP32L := INT_TO_DINT(R0Z6);
                    IF VMTEMP32L < 0 THEN
                      VMTEMP32L := VMTEMP32L + 65536;
                    END_IF;
                    VMSLOT[(Z3 - 4000) / 4].SLNUM := VMTEMP32L;
                    VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                  ELSIF Z8 = 3 THEN
                    VMTEMP32 := R0Z6;
                    VMTEMP32HI := R1Z6;
                    VMSLOT[(Z3 - 4000) / 4].SLNUM := VMTEMP32L;
                    VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                  ELSIF Z8 = 4 THEN
                    VMTEMP32 := R0Z6;
                    VMTEMP32HI := R1Z6;
                    VMSLOTF[(Z3 - 4000) / 4].SLNUM := VMTEMP32F;
                    VMSLOT[(Z3 - 4000) / 4].SLTAG := 5;
                  ELSE
                    VMSLOT[(Z3 - 4000) / 4].SLNUM := INT_TO_DINT(R0Z6);
                    VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                  END_IF;
                ELSIF Z5 = 3 THEN
                  IF Z8 = 2 THEN
                    VMTEMP32 := ZR0Z6;
                    VMTEMP32HI := ZR1Z6;
                    VMSLOT[(Z3 - 4000) / 4].SLNUM := VMTEMP32L;
                    VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                  ELSIF Z8 = 1 THEN
                    VMTEMP32L := INT_TO_DINT(ZR0Z6);
                    IF VMTEMP32L < 0 THEN
                      VMTEMP32L := VMTEMP32L + 65536;
                    END_IF;
                    VMSLOT[(Z3 - 4000) / 4].SLNUM := VMTEMP32L;
                    VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                  ELSIF Z8 = 3 THEN
                    VMTEMP32 := ZR0Z6;
                    VMTEMP32HI := ZR1Z6;
                    VMSLOT[(Z3 - 4000) / 4].SLNUM := VMTEMP32L;
                    VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                  ELSIF Z8 = 4 THEN
                    VMTEMP32 := ZR0Z6;
                    VMTEMP32HI := ZR1Z6;
                    VMSLOTF[(Z3 - 4000) / 4].SLNUM := VMTEMP32F;
                    VMSLOT[(Z3 - 4000) / 4].SLTAG := 5;
                  ELSE
                    VMSLOT[(Z3 - 4000) / 4].SLNUM := INT_TO_DINT(ZR0Z6);
                    VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                  END_IF;
                ELSIF Z5 = 4 THEN
                  IF Z8 = 5 THEN
                    IF M0Z6 THEN
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := 1;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 3;
                    ELSE
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := 0;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 2;
                    END_IF;
                  ELSE
                    IF Z8 = 2 THEN
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := K8M0Z6;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                    ELSIF Z8 = 1 THEN
                      VMTEMP32L := INT_TO_DINT(K4M0Z6);
                      IF VMTEMP32L < 0 THEN
                        VMTEMP32L := VMTEMP32L + 65536;
                      END_IF;
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := VMTEMP32L;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                    ELSIF Z8 = 3 THEN
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := K8M0Z6;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                    ELSIF Z8 = 4 THEN
                      VMTEMP32L := K8M0Z6;
                      VMSLOTF[(Z3 - 4000) / 4].SLNUM := VMTEMP32F;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 5;
                    ELSE
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := INT_TO_DINT(K4M0Z6);
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                    END_IF;
                  END_IF;
                ELSIF Z5 = 5 THEN
                  IF Z8 = 5 THEN
                    IF L0Z6 THEN
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := 1;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 3;
                    ELSE
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := 0;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 2;
                    END_IF;
                  ELSE
                    IF Z8 = 2 THEN
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := K8L0Z6;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                    ELSIF Z8 = 1 THEN
                      VMTEMP32L := INT_TO_DINT(K4L0Z6);
                      IF VMTEMP32L < 0 THEN
                        VMTEMP32L := VMTEMP32L + 65536;
                      END_IF;
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := VMTEMP32L;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                    ELSIF Z8 = 3 THEN
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := K8L0Z6;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                    ELSIF Z8 = 4 THEN
                      VMTEMP32L := K8L0Z6;
                      VMSLOTF[(Z3 - 4000) / 4].SLNUM := VMTEMP32F;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 5;
                    ELSE
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := INT_TO_DINT(K4L0Z6);
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                    END_IF;
                  END_IF;
                ELSIF Z5 = 6 THEN
                  IF Z8 = 5 THEN
                    IF B0Z6 THEN
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := 1;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 3;
                    ELSE
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := 0;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 2;
                    END_IF;
                  ELSE
                    IF Z8 = 2 THEN
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := K8B0Z6;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                    ELSIF Z8 = 1 THEN
                      VMTEMP32L := INT_TO_DINT(K4B0Z6);
                      IF VMTEMP32L < 0 THEN
                        VMTEMP32L := VMTEMP32L + 65536;
                      END_IF;
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := VMTEMP32L;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                    ELSIF Z8 = 3 THEN
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := K8B0Z6;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                    ELSIF Z8 = 4 THEN
                      VMTEMP32L := K8B0Z6;
                      VMSLOTF[(Z3 - 4000) / 4].SLNUM := VMTEMP32F;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 5;
                    ELSE
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := INT_TO_DINT(K4B0Z6);
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                    END_IF;
                  END_IF;
                ELSIF Z5 = 7 THEN
                  IF Z8 = 5 THEN
                    IF X0Z6 THEN
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := 1;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 3;
                    ELSE
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := 0;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 2;
                    END_IF;
                  ELSE
                    IF Z8 = 2 THEN
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := K8X0Z6;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                    ELSIF Z8 = 1 THEN
                      VMTEMP32L := INT_TO_DINT(K4X0Z6);
                      IF VMTEMP32L < 0 THEN
                        VMTEMP32L := VMTEMP32L + 65536;
                      END_IF;
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := VMTEMP32L;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                    ELSIF Z8 = 3 THEN
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := K8X0Z6;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                    ELSIF Z8 = 4 THEN
                      VMTEMP32L := K8X0Z6;
                      VMSLOTF[(Z3 - 4000) / 4].SLNUM := VMTEMP32F;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 5;
                    ELSE
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := INT_TO_DINT(K4X0Z6);
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                    END_IF;
                  END_IF;
                ELSIF Z5 = 8 THEN
                  IF Z8 = 5 THEN
                    IF Y0Z6 THEN
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := 1;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 3;
                    ELSE
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := 0;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 2;
                    END_IF;
                  ELSE
                    IF Z8 = 2 THEN
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := K8Y0Z6;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                    ELSIF Z8 = 1 THEN
                      VMTEMP32L := INT_TO_DINT(K4Y0Z6);
                      IF VMTEMP32L < 0 THEN
                        VMTEMP32L := VMTEMP32L + 65536;
                      END_IF;
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := VMTEMP32L;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                    ELSIF Z8 = 3 THEN
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := K8Y0Z6;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                    ELSIF Z8 = 4 THEN
                      VMTEMP32L := K8Y0Z6;
                      VMSLOTF[(Z3 - 4000) / 4].SLNUM := VMTEMP32F;
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 5;
                    ELSE
                      VMSLOT[(Z3 - 4000) / 4].SLNUM := INT_TO_DINT(K4Y0Z6);
                      VMSLOT[(Z3 - 4000) / 4].SLTAG := 4;
                    END_IF;
                  END_IF;
                ELSE
                  (* 呼ぶ側が種別を確かめている。ここへは来ない *)
                  VMDISPATCH := 0;
                END_IF;
              END_FOR;
            END_IF;
            (* R[a] はデバイス参照から配列に変わる *)
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(VMW3677);   (* スロット番号 *)
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 8;
            (* 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない *)
            IF VMW3677 = VMARRAYSP THEN
              VMARRAYSP := VMARRAYSP + 1;
            END_IF;
          END_IF;
        ELSIF Z5 = 32 THEN
          (* sub *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG <> 7 THEN
            (* 探す文字列 *)
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
          IF VMSLOT[VMREGSLOT + VMOPERANDA + 2].SLTAG <> 7 THEN
            (* 置く文字列 *)
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
          (* **3 つめのオペランドは Z3 に載っています。** 組み立てで潰すので先に控える *)
          VMSTRSAVEDZ := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA + 2].SLNUM));   (* 置く文字列のスロット *)
          (* プールの空きスロットを決める *)
          IF VMARRAYSP >= 32 THEN
            (* 順に渡すぶんは尽きた。前の走査が残した空き表から配る *)
            (* 空き表から配る。32 なら尽きた印 *)
            VMW3677 := 32;
            (* アドレスを載せる Z を 1 本借りる *)
            VMW3681 := Z6;
            (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
            IF VMW3687 < 32 THEN
              FOR VMW3676 := VMW3687 TO 31 DO
                (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                Z6 := VMW3676 * 52 + 6012;
                (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                  VMW3677 := VMW3676;
                END_IF;
              END_FOR;
            END_IF;
            (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
            VMW3687 := VMW3677 + 1;
            (* 借りた Z を返す *)
            Z6 := VMW3681;
            IF VMW3677 >= 32 THEN
              (* 空き表も尽きた。**ここで初めて走査する** *)
              (* --- 回収 (使い切ったときだけ走る) --- *)
              (* アドレスを載せる Z を 2 本借りる。確保の場所ごとに空きが違う *)
              VMW3681 := Z6;
              VMW3682 := Z7;
              (* 印と走査済みを消す *)
              FOR VMW3676 := 0 TO 31 DO
                Z6 := VMW3676 * 52 + 6012;
                D1Z6 := 0;
                D2Z6 := 0;
              END_FOR;
              (* ルート。レジスタ全 80 個と汎用グローバル 300 個 *)
              (* **窓ではなく物理的な全レジスタ。** 外側のフレームの値も生きている *)
              FOR VMW3676 := 0 TO 379 DO
                IF VMW3676 < 80 THEN
                  Z7 := VMW3676 * 4 + 4076;
                ELSE
                  Z7 := (VMW3676 - 80) * 4 + 4812;
                END_IF;
                VMW3678 := D0Z7;
                IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                  IF VMW3678 = 9 THEN
                    (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                    (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                    Z6 := (D1Z7) * 52 + 6012;
                    IF D1Z6 = 0 THEN
                      D1Z6 := 8;
                      VMW3680 := 1;
                    END_IF;
                    Z6 := (D2Z7) * 52 + 6012;
                    IF D1Z6 = 0 THEN
                      D1Z6 := 8;
                      VMW3680 := 1;
                    END_IF;
                  ELSIF VMW3678 = 10 THEN
                    (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                    IF D1Z7 > 0 THEN
                      Z6 := (D1Z7 - 1) * 52 + 6012;
                      IF D1Z6 = 0 THEN
                        D1Z6 := 10;
                        VMW3680 := 1;
                      END_IF;
                    END_IF;
                  ELSE
                    (* 文字列と配列。値がそのままスロット番号 *)
                    Z6 := (D1Z7) * 52 + 6012;
                    IF D1Z6 = 0 THEN
                      D1Z6 := VMW3678;
                      VMW3680 := 1;
                    END_IF;
                  END_IF;
                END_IF;
              END_FOR;
              (* 確保してレジスタへ書くまでのスロット。**まだどこからも届かない** *)
              (* 1 つの命令で 2 つ取るところ (ハッシュ) で要る。0 なら無し *)
              IF VMW3679 > 0 THEN
                Z6 := (VMW3679 - 1) * 52 + 6012;
                IF D1Z6 = 0 THEN
                  D1Z6 := 8;
                  VMW3680 := 1;
                END_IF;
              END_IF;
              (* 到達性を伝播する。印の付いたスロットの中身も辿る *)
              (* **印が増えなくなったら空回りします。** 最悪 32 周 *)
              (* **BREAK は使いません。** 命令ループの BREAK と違って内側の FOR を *)
              (* 抜けるだけですが、エラーの BREAK と見分けが付かなくなります *)
              (* ルート走査で印が付いているので 1 周は回す *)
              VMW3680 := 1;
              FOR VMW3683 := 0 TO 31 DO
                IF VMW3680 <> 0 THEN
                  VMW3680 := 0;
                  FOR VMW3676 := 0 TO 31 DO
                    Z6 := VMW3676 * 52 + 6012;
                    (* 見出しのアドレスを覚える。印を付けるときに Z6 が壊れる *)
                    VMW3684 := Z6;
                    VMW3678 := D1Z6;
                    IF VMW3678 <> 0 THEN
                      IF D2Z6 = 0 THEN
                        D2Z6 := 1;
                        (* 文字列の中身はバイト列。辿らない *)
                        IF VMW3678 <> 7 THEN
                          IF VMW3678 = 10 THEN
                            (* インスタンス変数は容量いっぱい使う *)
                            VMW3686 := 12;
                          ELSE
                            (* 配列は要素数まで *)
                            VMW3686 := D0Z6;
                          END_IF;
                          (* **要素数 0 では 1 つも見ない。** 書いていない要素を値スロットと *)
                          (* して読むと、前に入っていた文字列のバイト列が型タグに見え、 *)
                          (* プールの外へ印を書きに行くことがある *)
                          (* 符号なしなので 0 - 1 が 65535 になるのも同じ理由で避ける *)
                          IF VMW3686 > 0 THEN
                            VMW3686 := VMW3686 - 1;
                            (* 要素は値スロットの並び。ルートと同じ手で印を付ける *)
                            FOR VMW3685 := 0 TO VMW3686 DO
                              Z7 := VMW3684 + 4 + VMW3685 * 4;
                              VMW3678 := D0Z7;
                              IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                                IF VMW3678 = 9 THEN
                                  (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                                  (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                                  Z6 := (D1Z7) * 52 + 6012;
                                  IF D1Z6 = 0 THEN
                                    D1Z6 := 8;
                                    VMW3680 := 1;
                                  END_IF;
                                  Z6 := (D2Z7) * 52 + 6012;
                                  IF D1Z6 = 0 THEN
                                    D1Z6 := 8;
                                    VMW3680 := 1;
                                  END_IF;
                                ELSIF VMW3678 = 10 THEN
                                  (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                                  IF D1Z7 > 0 THEN
                                    Z6 := (D1Z7 - 1) * 52 + 6012;
                                    IF D1Z6 = 0 THEN
                                      D1Z6 := 10;
                                      VMW3680 := 1;
                                    END_IF;
                                  END_IF;
                                ELSE
                                  (* 文字列と配列。値がそのままスロット番号 *)
                                  Z6 := (D1Z7) * 52 + 6012;
                                  IF D1Z6 = 0 THEN
                                    D1Z6 := VMW3678;
                                    VMW3680 := 1;
                                  END_IF;
                                END_IF;
                              END_IF;
                            END_FOR;
                          END_IF;
                        END_IF;
                      END_IF;
                    END_IF;
                  END_FOR;
                END_IF;
              END_FOR;
              (* **印はここから空き表になる。** しおりを先頭へ戻す *)
              VMW3687 := 0;
              (* 借りた Z を返す *)
              Z6 := VMW3681;
              Z7 := VMW3682;
              (* 空き表から配る。32 なら尽きた印 *)
              VMW3677 := 32;
              (* アドレスを載せる Z を 1 本借りる *)
              VMW3681 := Z6;
              (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
              IF VMW3687 < 32 THEN
                FOR VMW3676 := VMW3687 TO 31 DO
                  (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                  Z6 := VMW3676 * 52 + 6012;
                  (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                  IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                    VMW3677 := VMW3676;
                  END_IF;
                END_FOR;
              END_IF;
              (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
              VMW3687 := VMW3677 + 1;
              (* 借りた Z を返す *)
              Z6 := VMW3681;
              IF VMW3677 >= 32 THEN
                (* 全スロットが生きている。回収しても足りない *)
                VMSTATUS := 3;
                VMERROR := 10;
                EXIT;
              END_IF;
            END_IF;
          ELSE
            (* まだ順に渡せる *)
            VMW3677 := VMARRAYSP;
          END_IF;
          Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
          Z4 := Z4 * 52 + 6012;
          VMSTRCOUNT := D0Z4;   (* 元のバイト数 *)
          Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM));
          Z4 := Z4 * 52 + 6012;
          VMSTRTARGET := D0Z4;   (* 探す長さ *)
          VMSTRFOUND := VMSTRCOUNT + 1;   (* 見つからない印 *)
          IF VMSTRTARGET = 0 THEN
            (* 探す文字列が空。Ruby の sub と同じく先頭に挟む *)
            VMSTRFOUND := 0;
          ELSE
            IF VMSTRCOUNT >= VMSTRTARGET THEN
              VMSTRSKIP := 0;
              Z6 := VMSTRCOUNT - VMSTRTARGET;   (* 最後に試せる位置 *)
              FOR VMSTRINDEX := 0 TO Z6 DO
                IF VMSTRFOUND > VMSTRCOUNT THEN
                  (* まだ見つかっていないときだけ見る *)
                  Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
                  Z4 := Z4 * 52 + 6012;
                  Z8 := VMSTRINDEX / 2;
                  Z7 := Z8 + Z4 + 4;
                  Z7 := D0Z7;
                  Z8 := Z7 / 256;
                  Z7 := Z7 - Z8 * 256;
                  IF Z7 < 0 THEN
                    Z7 := Z7 + 256;
                    Z8 := Z8 - 1;
                  END_IF;
                  IF Z8 < 0 THEN
                    Z8 := Z8 + 256;
                  END_IF;
                  IF VMSTRINDEX - (VMSTRINDEX / 2) * 2 = 0 THEN
                    Z7 := Z8;   (* 偶数の位置は上位バイト *)
                  END_IF;
                  (* この位置が文字の先頭かどうか *)
                  VMSTRFLAG := 1;
                  IF VMSTRENCODING = 0 THEN
                    (* 継続バイト (10xxxxxx) は文字の途中 *)
                    IF (Z7 >= 128) AND (Z7 < 192) THEN
                      VMSTRFLAG := 0;
                    END_IF;
                  ELSIF VMSTRENCODING = 1 THEN
                    IF VMSTRSKIP = 1 THEN
                      (* 先導バイトの次は後続バイト *)
                      VMSTRFLAG := 0;
                      VMSTRSKIP := 0;
                    ELSE
                      (* 先導バイト (0x81-0x9F, 0xE0-0xEF) なら次のバイトは後続 *)
                      IF (Z7 >= 129) AND (Z7 <= 159) THEN
                        VMSTRSKIP := 1;
                      END_IF;
                      IF (Z7 >= 224) AND (Z7 <= 239) THEN
                        VMSTRSKIP := 1;
                      END_IF;
                    END_IF;
                  END_IF;
                  (* ASCII はどのバイトも文字の先頭なので何も見ない *)
                  IF VMSTRFLAG = 1 THEN
                    VMSTRTEMP := VMSTRTARGET - 1;
                    FOR Z5 := 0 TO VMSTRTEMP DO
                      IF VMSTRFLAG = 1 THEN
                        (* まだ合っているあいだだけ見る *)
                        Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
                        Z4 := Z4 * 52 + 6012;
                        VMSTRLIMIT := VMSTRINDEX + Z5;   (* 元の位置 *)
                        Z8 := VMSTRLIMIT / 2;
                        Z7 := Z8 + Z4 + 4;
                        Z7 := D0Z7;
                        Z8 := Z7 / 256;
                        Z7 := Z7 - Z8 * 256;
                        IF Z7 < 0 THEN
                          Z7 := Z7 + 256;
                          Z8 := Z8 - 1;
                        END_IF;
                        IF Z8 < 0 THEN
                          Z8 := Z8 + 256;
                        END_IF;
                        IF VMSTRLIMIT - (VMSTRLIMIT / 2) * 2 = 0 THEN
                          Z7 := Z8;   (* 偶数の位置は上位バイト *)
                        END_IF;
                        VMSTRLIMIT := Z7;   (* 元のバイト *)
                        Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM));
                        Z4 := Z4 * 52 + 6012;
                        Z8 := Z5 / 2;
                        Z7 := Z8 + Z4 + 4;
                        Z7 := D0Z7;
                        Z8 := Z7 / 256;
                        Z7 := Z7 - Z8 * 256;
                        IF Z7 < 0 THEN
                          Z7 := Z7 + 256;
                          Z8 := Z8 - 1;
                        END_IF;
                        IF Z8 < 0 THEN
                          Z8 := Z8 + 256;
                        END_IF;
                        IF Z5 - (Z5 / 2) * 2 = 0 THEN
                          Z7 := Z8;   (* 偶数の位置は上位バイト *)
                        END_IF;
                        IF VMSTRLIMIT <> Z7 THEN
                          VMSTRFLAG := 0;
                        END_IF;
                      END_IF;
                    END_FOR;
                    IF VMSTRFLAG = 1 THEN
                      VMSTRFOUND := VMSTRINDEX;
                    END_IF;
                  END_IF;
                END_IF;
              END_FOR;
            END_IF;
          END_IF;
          IF VMSTRFOUND > VMSTRCOUNT THEN
            (* 見つからない。前半を全部、後半は無しにして元の写しにする *)
            VMSTRFLAG := 0;
            VMSTRFOUND := VMSTRCOUNT;
            VMSTRFOUNDEND := VMSTRCOUNT;
          ELSE
            VMSTRFLAG := 1;
            VMSTRFOUNDEND := VMSTRFOUND + VMSTRTARGET;   (* 置き換えた後ろの続き *)
          END_IF;
          (* 探す長さはもう使わない。**置く長さに持ち替える** (継ぎ足しが潰さない場所) *)
          Z4 := VMSTRSAVEDZ;
          Z4 := Z4 * 52 + 6012;
          VMSTRTARGET := D0Z4;
          IF VMSTRFLAG = 0 THEN
            VMSTRTARGET := 0;   (* 見つからないので置かない *)
          END_IF;
          (* **置き換えは 1 か所だけ**なので結果の長さは先に決まる。FOR の外で見る *)
          Z5 := VMSTRCOUNT - VMSTRFOUNDEND;   (* 後半のバイト数 *)
          Z6 := VMSTRFOUND + VMSTRTARGET;
          Z6 := Z6 + Z5;
          IF Z6 > 96 THEN
            VMSTATUS := 3;
            VMERROR := 10;
            EXIT;
          END_IF;
          (* 新しいスロットへ 前半 + 置く文字列 + 後半 を継ぎ足す *)
          Z3 := VMW3677 * 52 + 6012;
          D0Z3 := 0;
          VMTEMP32L := 0;   (* 空から始める *)
          Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
          Z4 := Z4 * 52 + 6012;
          VMTEMP32BL := INT_TO_DINT(VMSTRFOUND);   (* 前半 *)
          IF VMTEMP32BL > 0 THEN
            Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
            Z6 := Z6 - 1;
            FOR Z5 := 0 TO Z6 DO
              (* 継ぎ足す元のバイトを 1 つ取り出す *)
              Z7 := Z5 / 2;
              Z8 := Z7 + Z4 + 4;
              Z8 := D0Z8;
              Z7 := Z7 * 2;
              IF Z5 = Z7 THEN
                (* 偶数の位置は上位バイト *)
                VMDISPATCH := Z8 / 256;
                Z8 := Z8 - VMDISPATCH * 256;
                IF Z8 < 0 THEN
                  VMDISPATCH := VMDISPATCH - 1;
                END_IF;
                IF VMDISPATCH < 0 THEN
                  VMDISPATCH := VMDISPATCH + 256;
                END_IF;
                Z8 := VMDISPATCH;
              ELSE
                (* 奇数の位置は下位バイト *)
                Z7 := Z8 / 256;
                Z8 := Z8 - Z7 * 256;
                IF Z8 < 0 THEN
                  Z8 := Z8 + 256;
                END_IF;
              END_IF;
              (* 書き先の位置 (継ぎ足す先の長さ + 何バイト目か) *)
              VMSTRTEMP := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L)) + Z5;
              Z7 := VMSTRTEMP;
              Z7 := Z7 / 2;
              Z7 := Z7 + Z3 + 4;
              VMSTRLIMIT := VMSTRTEMP / 2;
              VMSTRLIMIT := VMSTRLIMIT * 2;
              IF VMSTRTEMP = VMSTRLIMIT THEN
                (* 偶数。下位バイトは 0 にしておく (次のバイトか詰め物が入る) *)
                D0Z7 := Z8 * 256;
              ELSE
                (* 奇数。上位バイトを残して下位に入れる *)
                VMSTRLIMIT := D0Z7;
                VMDISPATCH := VMSTRLIMIT / 256;
                VMSTRLIMIT := VMSTRLIMIT - VMDISPATCH * 256;
                IF VMSTRLIMIT < 0 THEN
                  VMDISPATCH := VMDISPATCH - 1;
                END_IF;
                IF VMDISPATCH < 0 THEN
                  VMDISPATCH := VMDISPATCH + 256;
                END_IF;
                VMSTRLIMIT := VMDISPATCH;
                D0Z7 := VMSTRLIMIT * 256 + Z8;
              END_IF;
            END_FOR;
          END_IF;
          (* 長さを更新する *)
          VMTEMP32L := VMTEMP32L + VMTEMP32BL;
          D0Z3 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
          Z4 := VMSTRSAVEDZ;
          Z4 := Z4 * 52 + 6012;
          VMTEMP32BL := INT_TO_DINT(VMSTRTARGET);   (* 置く文字列 *)
          IF VMTEMP32BL > 0 THEN
            Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
            Z6 := Z6 - 1;
            FOR Z5 := 0 TO Z6 DO
              (* 継ぎ足す元のバイトを 1 つ取り出す *)
              Z7 := Z5 / 2;
              Z8 := Z7 + Z4 + 4;
              Z8 := D0Z8;
              Z7 := Z7 * 2;
              IF Z5 = Z7 THEN
                (* 偶数の位置は上位バイト *)
                VMDISPATCH := Z8 / 256;
                Z8 := Z8 - VMDISPATCH * 256;
                IF Z8 < 0 THEN
                  VMDISPATCH := VMDISPATCH - 1;
                END_IF;
                IF VMDISPATCH < 0 THEN
                  VMDISPATCH := VMDISPATCH + 256;
                END_IF;
                Z8 := VMDISPATCH;
              ELSE
                (* 奇数の位置は下位バイト *)
                Z7 := Z8 / 256;
                Z8 := Z8 - Z7 * 256;
                IF Z8 < 0 THEN
                  Z8 := Z8 + 256;
                END_IF;
              END_IF;
              (* 書き先の位置 (継ぎ足す先の長さ + 何バイト目か) *)
              VMSTRTEMP := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L)) + Z5;
              Z7 := VMSTRTEMP;
              Z7 := Z7 / 2;
              Z7 := Z7 + Z3 + 4;
              VMSTRLIMIT := VMSTRTEMP / 2;
              VMSTRLIMIT := VMSTRLIMIT * 2;
              IF VMSTRTEMP = VMSTRLIMIT THEN
                (* 偶数。下位バイトは 0 にしておく (次のバイトか詰め物が入る) *)
                D0Z7 := Z8 * 256;
              ELSE
                (* 奇数。上位バイトを残して下位に入れる *)
                VMSTRLIMIT := D0Z7;
                VMDISPATCH := VMSTRLIMIT / 256;
                VMSTRLIMIT := VMSTRLIMIT - VMDISPATCH * 256;
                IF VMSTRLIMIT < 0 THEN
                  VMDISPATCH := VMDISPATCH - 1;
                END_IF;
                IF VMDISPATCH < 0 THEN
                  VMDISPATCH := VMDISPATCH + 256;
                END_IF;
                VMSTRLIMIT := VMDISPATCH;
                D0Z7 := VMSTRLIMIT * 256 + Z8;
              END_IF;
            END_FOR;
          END_IF;
          (* 長さを更新する *)
          VMTEMP32L := VMTEMP32L + VMTEMP32BL;
          D0Z3 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
          Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
          Z4 := Z4 * 52 + 6012;
          VMTEMP32BL := INT_TO_DINT(VMSTRCOUNT) - INT_TO_DINT(VMSTRFOUNDEND);   (* 後半 *)
          IF VMTEMP32BL > 0 THEN
            Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
            Z6 := Z6 - 1;
            FOR Z5 := 0 TO Z6 DO
              (* 継ぎ足す元のバイトを 1 つ取り出す *)
              VMSTRSKIP := VMSTRFOUNDEND + Z5;   (* 元の位置 *)
              Z7 := VMSTRSKIP / 2;
              Z8 := Z7 + Z4 + 4;
              Z8 := D0Z8;
              Z7 := Z7 * 2;
              IF VMSTRSKIP = Z7 THEN
                (* 偶数の位置は上位バイト *)
                VMDISPATCH := Z8 / 256;
                Z8 := Z8 - VMDISPATCH * 256;
                IF Z8 < 0 THEN
                  VMDISPATCH := VMDISPATCH - 1;
                END_IF;
                IF VMDISPATCH < 0 THEN
                  VMDISPATCH := VMDISPATCH + 256;
                END_IF;
                Z8 := VMDISPATCH;
              ELSE
                (* 奇数の位置は下位バイト *)
                Z7 := Z8 / 256;
                Z8 := Z8 - Z7 * 256;
                IF Z8 < 0 THEN
                  Z8 := Z8 + 256;
                END_IF;
              END_IF;
              (* 書き先の位置 (継ぎ足す先の長さ + 何バイト目か) *)
              VMSTRTEMP := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L)) + Z5;
              Z7 := VMSTRTEMP;
              Z7 := Z7 / 2;
              Z7 := Z7 + Z3 + 4;
              VMSTRLIMIT := VMSTRTEMP / 2;
              VMSTRLIMIT := VMSTRLIMIT * 2;
              IF VMSTRTEMP = VMSTRLIMIT THEN
                (* 偶数。下位バイトは 0 にしておく (次のバイトか詰め物が入る) *)
                D0Z7 := Z8 * 256;
              ELSE
                (* 奇数。上位バイトを残して下位に入れる *)
                VMSTRLIMIT := D0Z7;
                VMDISPATCH := VMSTRLIMIT / 256;
                VMSTRLIMIT := VMSTRLIMIT - VMDISPATCH * 256;
                IF VMSTRLIMIT < 0 THEN
                  VMDISPATCH := VMDISPATCH - 1;
                END_IF;
                IF VMDISPATCH < 0 THEN
                  VMDISPATCH := VMDISPATCH + 256;
                END_IF;
                VMSTRLIMIT := VMDISPATCH;
                D0Z7 := VMSTRLIMIT * 256 + Z8;
              END_IF;
            END_FOR;
          END_IF;
          (* 長さを更新する *)
          VMTEMP32L := VMTEMP32L + VMTEMP32BL;
          D0Z3 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(VMW3677);   (* スロット番号 *)
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 7;
          (* 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない *)
          IF VMW3677 = VMARRAYSP THEN
            VMARRAYSP := VMARRAYSP + 1;
          END_IF;
        ELSIF Z5 = 28 THEN
          (* new *)
          (* **組み込みクラスは作るものが違う。** メソッド表の行も持たない *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 14 THEN
            IF VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0 = 2 THEN
              (* **Hash.new は引数を取れません。** 既定値 (Hash.new(0)) を *)
              (* 覚える場所が無いためです (見出しの空きが 1 ワードしかない) *)
              IF VMOPERANDC <> 0 THEN
                VMSTATUS := 3;
                VMERROR := 3;
                EXIT;
              END_IF;
              (* ハッシュは配列 2 本。**別々に取る。** 回収が返すスロットは連続しない *)
              (* プールの空きスロットを決める *)
              IF VMARRAYSP >= 32 THEN
                (* 順に渡すぶんは尽きた。前の走査が残した空き表から配る *)
                (* 空き表から配る。32 なら尽きた印 *)
                VMW3677 := 32;
                (* アドレスを載せる Z を 1 本借りる *)
                VMW3681 := Z6;
                (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
                IF VMW3687 < 32 THEN
                  FOR VMW3676 := VMW3687 TO 31 DO
                    (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                    Z6 := VMW3676 * 52 + 6012;
                    (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                    IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                      VMW3677 := VMW3676;
                    END_IF;
                  END_FOR;
                END_IF;
                (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
                VMW3687 := VMW3677 + 1;
                (* 借りた Z を返す *)
                Z6 := VMW3681;
                IF VMW3677 >= 32 THEN
                  (* 空き表も尽きた。**ここで初めて走査する** *)
                  (* --- 回収 (使い切ったときだけ走る) --- *)
                  (* アドレスを載せる Z を 2 本借りる。確保の場所ごとに空きが違う *)
                  VMW3681 := Z6;
                  VMW3682 := Z7;
                  (* 印と走査済みを消す *)
                  FOR VMW3676 := 0 TO 31 DO
                    Z6 := VMW3676 * 52 + 6012;
                    D1Z6 := 0;
                    D2Z6 := 0;
                  END_FOR;
                  (* ルート。レジスタ全 80 個と汎用グローバル 300 個 *)
                  (* **窓ではなく物理的な全レジスタ。** 外側のフレームの値も生きている *)
                  FOR VMW3676 := 0 TO 379 DO
                    IF VMW3676 < 80 THEN
                      Z7 := VMW3676 * 4 + 4076;
                    ELSE
                      Z7 := (VMW3676 - 80) * 4 + 4812;
                    END_IF;
                    VMW3678 := D0Z7;
                    IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                      IF VMW3678 = 9 THEN
                        (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                        (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                        Z6 := (D1Z7) * 52 + 6012;
                        IF D1Z6 = 0 THEN
                          D1Z6 := 8;
                          VMW3680 := 1;
                        END_IF;
                        Z6 := (D2Z7) * 52 + 6012;
                        IF D1Z6 = 0 THEN
                          D1Z6 := 8;
                          VMW3680 := 1;
                        END_IF;
                      ELSIF VMW3678 = 10 THEN
                        (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                        IF D1Z7 > 0 THEN
                          Z6 := (D1Z7 - 1) * 52 + 6012;
                          IF D1Z6 = 0 THEN
                            D1Z6 := 10;
                            VMW3680 := 1;
                          END_IF;
                        END_IF;
                      ELSE
                        (* 文字列と配列。値がそのままスロット番号 *)
                        Z6 := (D1Z7) * 52 + 6012;
                        IF D1Z6 = 0 THEN
                          D1Z6 := VMW3678;
                          VMW3680 := 1;
                        END_IF;
                      END_IF;
                    END_IF;
                  END_FOR;
                  (* 確保してレジスタへ書くまでのスロット。**まだどこからも届かない** *)
                  (* 1 つの命令で 2 つ取るところ (ハッシュ) で要る。0 なら無し *)
                  IF VMW3679 > 0 THEN
                    Z6 := (VMW3679 - 1) * 52 + 6012;
                    IF D1Z6 = 0 THEN
                      D1Z6 := 8;
                      VMW3680 := 1;
                    END_IF;
                  END_IF;
                  (* 到達性を伝播する。印の付いたスロットの中身も辿る *)
                  (* **印が増えなくなったら空回りします。** 最悪 32 周 *)
                  (* **BREAK は使いません。** 命令ループの BREAK と違って内側の FOR を *)
                  (* 抜けるだけですが、エラーの BREAK と見分けが付かなくなります *)
                  (* ルート走査で印が付いているので 1 周は回す *)
                  VMW3680 := 1;
                  FOR VMW3683 := 0 TO 31 DO
                    IF VMW3680 <> 0 THEN
                      VMW3680 := 0;
                      FOR VMW3676 := 0 TO 31 DO
                        Z6 := VMW3676 * 52 + 6012;
                        (* 見出しのアドレスを覚える。印を付けるときに Z6 が壊れる *)
                        VMW3684 := Z6;
                        VMW3678 := D1Z6;
                        IF VMW3678 <> 0 THEN
                          IF D2Z6 = 0 THEN
                            D2Z6 := 1;
                            (* 文字列の中身はバイト列。辿らない *)
                            IF VMW3678 <> 7 THEN
                              IF VMW3678 = 10 THEN
                                (* インスタンス変数は容量いっぱい使う *)
                                VMW3686 := 12;
                              ELSE
                                (* 配列は要素数まで *)
                                VMW3686 := D0Z6;
                              END_IF;
                              (* **要素数 0 では 1 つも見ない。** 書いていない要素を値スロットと *)
                              (* して読むと、前に入っていた文字列のバイト列が型タグに見え、 *)
                              (* プールの外へ印を書きに行くことがある *)
                              (* 符号なしなので 0 - 1 が 65535 になるのも同じ理由で避ける *)
                              IF VMW3686 > 0 THEN
                                VMW3686 := VMW3686 - 1;
                                (* 要素は値スロットの並び。ルートと同じ手で印を付ける *)
                                FOR VMW3685 := 0 TO VMW3686 DO
                                  Z7 := VMW3684 + 4 + VMW3685 * 4;
                                  VMW3678 := D0Z7;
                                  IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                                    IF VMW3678 = 9 THEN
                                      (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                                      (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                                      Z6 := (D1Z7) * 52 + 6012;
                                      IF D1Z6 = 0 THEN
                                        D1Z6 := 8;
                                        VMW3680 := 1;
                                      END_IF;
                                      Z6 := (D2Z7) * 52 + 6012;
                                      IF D1Z6 = 0 THEN
                                        D1Z6 := 8;
                                        VMW3680 := 1;
                                      END_IF;
                                    ELSIF VMW3678 = 10 THEN
                                      (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                                      IF D1Z7 > 0 THEN
                                        Z6 := (D1Z7 - 1) * 52 + 6012;
                                        IF D1Z6 = 0 THEN
                                          D1Z6 := 10;
                                          VMW3680 := 1;
                                        END_IF;
                                      END_IF;
                                    ELSE
                                      (* 文字列と配列。値がそのままスロット番号 *)
                                      Z6 := (D1Z7) * 52 + 6012;
                                      IF D1Z6 = 0 THEN
                                        D1Z6 := VMW3678;
                                        VMW3680 := 1;
                                      END_IF;
                                    END_IF;
                                  END_IF;
                                END_FOR;
                              END_IF;
                            END_IF;
                          END_IF;
                        END_IF;
                      END_FOR;
                    END_IF;
                  END_FOR;
                  (* **印はここから空き表になる。** しおりを先頭へ戻す *)
                  VMW3687 := 0;
                  (* 借りた Z を返す *)
                  Z6 := VMW3681;
                  Z7 := VMW3682;
                  (* 空き表から配る。32 なら尽きた印 *)
                  VMW3677 := 32;
                  (* アドレスを載せる Z を 1 本借りる *)
                  VMW3681 := Z6;
                  (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
                  IF VMW3687 < 32 THEN
                    FOR VMW3676 := VMW3687 TO 31 DO
                      (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                      Z6 := VMW3676 * 52 + 6012;
                      (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                      IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                        VMW3677 := VMW3676;
                      END_IF;
                    END_FOR;
                  END_IF;
                  (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
                  VMW3687 := VMW3677 + 1;
                  (* 借りた Z を返す *)
                  Z6 := VMW3681;
                  IF VMW3677 >= 32 THEN
                    (* 全スロットが生きている。回収しても足りない *)
                    VMSTATUS := 3;
                    VMERROR := 10;
                    EXIT;
                  END_IF;
                END_IF;
              ELSE
                (* まだ順に渡せる *)
                VMW3677 := VMARRAYSP;
              END_IF;
              Z2 := VMW3677 * 52 + 6012;
              D0Z2 := 0;
              (* **レジスタへ書くまで守る。** 2 本目の確保が回収を起こしたとき、 *)
              (* 1 本目はまだどのレジスタからも届かない *)
              VMW3679 := VMW3677 + 1;
              (* 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない *)
              IF VMW3677 = VMARRAYSP THEN
                VMARRAYSP := VMARRAYSP + 1;
              END_IF;
              (* プールの空きスロットを決める *)
              IF VMARRAYSP >= 32 THEN
                (* 順に渡すぶんは尽きた。前の走査が残した空き表から配る *)
                (* 空き表から配る。32 なら尽きた印 *)
                VMW3677 := 32;
                (* アドレスを載せる Z を 1 本借りる *)
                VMW3681 := Z6;
                (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
                IF VMW3687 < 32 THEN
                  FOR VMW3676 := VMW3687 TO 31 DO
                    (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                    Z6 := VMW3676 * 52 + 6012;
                    (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                    IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                      VMW3677 := VMW3676;
                    END_IF;
                  END_FOR;
                END_IF;
                (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
                VMW3687 := VMW3677 + 1;
                (* 借りた Z を返す *)
                Z6 := VMW3681;
                IF VMW3677 >= 32 THEN
                  (* 空き表も尽きた。**ここで初めて走査する** *)
                  (* --- 回収 (使い切ったときだけ走る) --- *)
                  (* アドレスを載せる Z を 2 本借りる。確保の場所ごとに空きが違う *)
                  VMW3681 := Z6;
                  VMW3682 := Z7;
                  (* 印と走査済みを消す *)
                  FOR VMW3676 := 0 TO 31 DO
                    Z6 := VMW3676 * 52 + 6012;
                    D1Z6 := 0;
                    D2Z6 := 0;
                  END_FOR;
                  (* ルート。レジスタ全 80 個と汎用グローバル 300 個 *)
                  (* **窓ではなく物理的な全レジスタ。** 外側のフレームの値も生きている *)
                  FOR VMW3676 := 0 TO 379 DO
                    IF VMW3676 < 80 THEN
                      Z7 := VMW3676 * 4 + 4076;
                    ELSE
                      Z7 := (VMW3676 - 80) * 4 + 4812;
                    END_IF;
                    VMW3678 := D0Z7;
                    IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                      IF VMW3678 = 9 THEN
                        (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                        (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                        Z6 := (D1Z7) * 52 + 6012;
                        IF D1Z6 = 0 THEN
                          D1Z6 := 8;
                          VMW3680 := 1;
                        END_IF;
                        Z6 := (D2Z7) * 52 + 6012;
                        IF D1Z6 = 0 THEN
                          D1Z6 := 8;
                          VMW3680 := 1;
                        END_IF;
                      ELSIF VMW3678 = 10 THEN
                        (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                        IF D1Z7 > 0 THEN
                          Z6 := (D1Z7 - 1) * 52 + 6012;
                          IF D1Z6 = 0 THEN
                            D1Z6 := 10;
                            VMW3680 := 1;
                          END_IF;
                        END_IF;
                      ELSE
                        (* 文字列と配列。値がそのままスロット番号 *)
                        Z6 := (D1Z7) * 52 + 6012;
                        IF D1Z6 = 0 THEN
                          D1Z6 := VMW3678;
                          VMW3680 := 1;
                        END_IF;
                      END_IF;
                    END_IF;
                  END_FOR;
                  (* 確保してレジスタへ書くまでのスロット。**まだどこからも届かない** *)
                  (* 1 つの命令で 2 つ取るところ (ハッシュ) で要る。0 なら無し *)
                  IF VMW3679 > 0 THEN
                    Z6 := (VMW3679 - 1) * 52 + 6012;
                    IF D1Z6 = 0 THEN
                      D1Z6 := 8;
                      VMW3680 := 1;
                    END_IF;
                  END_IF;
                  (* 到達性を伝播する。印の付いたスロットの中身も辿る *)
                  (* **印が増えなくなったら空回りします。** 最悪 32 周 *)
                  (* **BREAK は使いません。** 命令ループの BREAK と違って内側の FOR を *)
                  (* 抜けるだけですが、エラーの BREAK と見分けが付かなくなります *)
                  (* ルート走査で印が付いているので 1 周は回す *)
                  VMW3680 := 1;
                  FOR VMW3683 := 0 TO 31 DO
                    IF VMW3680 <> 0 THEN
                      VMW3680 := 0;
                      FOR VMW3676 := 0 TO 31 DO
                        Z6 := VMW3676 * 52 + 6012;
                        (* 見出しのアドレスを覚える。印を付けるときに Z6 が壊れる *)
                        VMW3684 := Z6;
                        VMW3678 := D1Z6;
                        IF VMW3678 <> 0 THEN
                          IF D2Z6 = 0 THEN
                            D2Z6 := 1;
                            (* 文字列の中身はバイト列。辿らない *)
                            IF VMW3678 <> 7 THEN
                              IF VMW3678 = 10 THEN
                                (* インスタンス変数は容量いっぱい使う *)
                                VMW3686 := 12;
                              ELSE
                                (* 配列は要素数まで *)
                                VMW3686 := D0Z6;
                              END_IF;
                              (* **要素数 0 では 1 つも見ない。** 書いていない要素を値スロットと *)
                              (* して読むと、前に入っていた文字列のバイト列が型タグに見え、 *)
                              (* プールの外へ印を書きに行くことがある *)
                              (* 符号なしなので 0 - 1 が 65535 になるのも同じ理由で避ける *)
                              IF VMW3686 > 0 THEN
                                VMW3686 := VMW3686 - 1;
                                (* 要素は値スロットの並び。ルートと同じ手で印を付ける *)
                                FOR VMW3685 := 0 TO VMW3686 DO
                                  Z7 := VMW3684 + 4 + VMW3685 * 4;
                                  VMW3678 := D0Z7;
                                  IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                                    IF VMW3678 = 9 THEN
                                      (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                                      (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                                      Z6 := (D1Z7) * 52 + 6012;
                                      IF D1Z6 = 0 THEN
                                        D1Z6 := 8;
                                        VMW3680 := 1;
                                      END_IF;
                                      Z6 := (D2Z7) * 52 + 6012;
                                      IF D1Z6 = 0 THEN
                                        D1Z6 := 8;
                                        VMW3680 := 1;
                                      END_IF;
                                    ELSIF VMW3678 = 10 THEN
                                      (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                                      IF D1Z7 > 0 THEN
                                        Z6 := (D1Z7 - 1) * 52 + 6012;
                                        IF D1Z6 = 0 THEN
                                          D1Z6 := 10;
                                          VMW3680 := 1;
                                        END_IF;
                                      END_IF;
                                    ELSE
                                      (* 文字列と配列。値がそのままスロット番号 *)
                                      Z6 := (D1Z7) * 52 + 6012;
                                      IF D1Z6 = 0 THEN
                                        D1Z6 := VMW3678;
                                        VMW3680 := 1;
                                      END_IF;
                                    END_IF;
                                  END_IF;
                                END_FOR;
                              END_IF;
                            END_IF;
                          END_IF;
                        END_IF;
                      END_FOR;
                    END_IF;
                  END_FOR;
                  (* **印はここから空き表になる。** しおりを先頭へ戻す *)
                  VMW3687 := 0;
                  (* 借りた Z を返す *)
                  Z6 := VMW3681;
                  Z7 := VMW3682;
                  (* 空き表から配る。32 なら尽きた印 *)
                  VMW3677 := 32;
                  (* アドレスを載せる Z を 1 本借りる *)
                  VMW3681 := Z6;
                  (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
                  IF VMW3687 < 32 THEN
                    FOR VMW3676 := VMW3687 TO 31 DO
                      (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                      Z6 := VMW3676 * 52 + 6012;
                      (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                      IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                        VMW3677 := VMW3676;
                      END_IF;
                    END_FOR;
                  END_IF;
                  (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
                  VMW3687 := VMW3677 + 1;
                  (* 借りた Z を返す *)
                  Z6 := VMW3681;
                  IF VMW3677 >= 32 THEN
                    (* 全スロットが生きている。回収しても足りない *)
                    VMSTATUS := 3;
                    VMERROR := 10;
                    EXIT;
                  END_IF;
                END_IF;
              ELSE
                (* まだ順に渡せる *)
                VMW3677 := VMARRAYSP;
              END_IF;
              Z3 := VMW3677 * 52 + 6012;
              D0Z3 := 0;
              (* 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない *)
              IF VMW3677 = VMARRAYSP THEN
                VMARRAYSP := VMARRAYSP + 1;
              END_IF;
              VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0 := VMW3679 - 1;   (* 鍵の配列 *)
              VMSLOTW[VMREGSLOT + VMOPERANDA].SLW1 := VMW3677;   (* 値の配列 *)
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 9;
              (* レジスタから届くようになったので守りを解く *)
              VMW3679 := 0;
            ELSE
              IF VMOPERANDC > 2 THEN
                (* Array.new が取るのは 0-2 個 *)
                VMSTATUS := 3;
                VMERROR := 3;
                EXIT;
              END_IF;
              (* **大きさは R[a+1] (枝の外で載せてある rhs)。** ここで載せ直すと *)
              (* 「別の枝でアドレスを載せた」で生成器が止まります *)
              (* 埋める値は R[a+2]。`[]` が使う鍵とは別にします (同じ理由) *)
              Z5 := 0;   (* 要素数。引数なしは空配列 *)
              IF VMOPERANDC > 0 THEN
                IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG <> 4 THEN
                  VMSTATUS := 3;
                  VMERROR := 4;
                  EXIT;
                END_IF;
                IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM < 0 THEN
                  VMSTATUS := 3;
                  VMERROR := 4;
                  EXIT;
                END_IF;
                IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM > 12 THEN
                  (* 1 スロットに収まらない大きさ *)
                  VMSTATUS := 3;
                  VMERROR := 10;
                  EXIT;
                END_IF;
                Z5 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM));
              END_IF;
              (* プールの空きスロットを決める *)
              IF VMARRAYSP >= 32 THEN
                (* 順に渡すぶんは尽きた。前の走査が残した空き表から配る *)
                (* 空き表から配る。32 なら尽きた印 *)
                VMW3677 := 32;
                (* アドレスを載せる Z を 1 本借りる *)
                VMW3681 := Z6;
                (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
                IF VMW3687 < 32 THEN
                  FOR VMW3676 := VMW3687 TO 31 DO
                    (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                    Z6 := VMW3676 * 52 + 6012;
                    (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                    IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                      VMW3677 := VMW3676;
                    END_IF;
                  END_FOR;
                END_IF;
                (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
                VMW3687 := VMW3677 + 1;
                (* 借りた Z を返す *)
                Z6 := VMW3681;
                IF VMW3677 >= 32 THEN
                  (* 空き表も尽きた。**ここで初めて走査する** *)
                  (* --- 回収 (使い切ったときだけ走る) --- *)
                  (* アドレスを載せる Z を 2 本借りる。確保の場所ごとに空きが違う *)
                  VMW3681 := Z6;
                  VMW3682 := Z7;
                  (* 印と走査済みを消す *)
                  FOR VMW3676 := 0 TO 31 DO
                    Z6 := VMW3676 * 52 + 6012;
                    D1Z6 := 0;
                    D2Z6 := 0;
                  END_FOR;
                  (* ルート。レジスタ全 80 個と汎用グローバル 300 個 *)
                  (* **窓ではなく物理的な全レジスタ。** 外側のフレームの値も生きている *)
                  FOR VMW3676 := 0 TO 379 DO
                    IF VMW3676 < 80 THEN
                      Z7 := VMW3676 * 4 + 4076;
                    ELSE
                      Z7 := (VMW3676 - 80) * 4 + 4812;
                    END_IF;
                    VMW3678 := D0Z7;
                    IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                      IF VMW3678 = 9 THEN
                        (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                        (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                        Z6 := (D1Z7) * 52 + 6012;
                        IF D1Z6 = 0 THEN
                          D1Z6 := 8;
                          VMW3680 := 1;
                        END_IF;
                        Z6 := (D2Z7) * 52 + 6012;
                        IF D1Z6 = 0 THEN
                          D1Z6 := 8;
                          VMW3680 := 1;
                        END_IF;
                      ELSIF VMW3678 = 10 THEN
                        (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                        IF D1Z7 > 0 THEN
                          Z6 := (D1Z7 - 1) * 52 + 6012;
                          IF D1Z6 = 0 THEN
                            D1Z6 := 10;
                            VMW3680 := 1;
                          END_IF;
                        END_IF;
                      ELSE
                        (* 文字列と配列。値がそのままスロット番号 *)
                        Z6 := (D1Z7) * 52 + 6012;
                        IF D1Z6 = 0 THEN
                          D1Z6 := VMW3678;
                          VMW3680 := 1;
                        END_IF;
                      END_IF;
                    END_IF;
                  END_FOR;
                  (* 確保してレジスタへ書くまでのスロット。**まだどこからも届かない** *)
                  (* 1 つの命令で 2 つ取るところ (ハッシュ) で要る。0 なら無し *)
                  IF VMW3679 > 0 THEN
                    Z6 := (VMW3679 - 1) * 52 + 6012;
                    IF D1Z6 = 0 THEN
                      D1Z6 := 8;
                      VMW3680 := 1;
                    END_IF;
                  END_IF;
                  (* 到達性を伝播する。印の付いたスロットの中身も辿る *)
                  (* **印が増えなくなったら空回りします。** 最悪 32 周 *)
                  (* **BREAK は使いません。** 命令ループの BREAK と違って内側の FOR を *)
                  (* 抜けるだけですが、エラーの BREAK と見分けが付かなくなります *)
                  (* ルート走査で印が付いているので 1 周は回す *)
                  VMW3680 := 1;
                  FOR VMW3683 := 0 TO 31 DO
                    IF VMW3680 <> 0 THEN
                      VMW3680 := 0;
                      FOR VMW3676 := 0 TO 31 DO
                        Z6 := VMW3676 * 52 + 6012;
                        (* 見出しのアドレスを覚える。印を付けるときに Z6 が壊れる *)
                        VMW3684 := Z6;
                        VMW3678 := D1Z6;
                        IF VMW3678 <> 0 THEN
                          IF D2Z6 = 0 THEN
                            D2Z6 := 1;
                            (* 文字列の中身はバイト列。辿らない *)
                            IF VMW3678 <> 7 THEN
                              IF VMW3678 = 10 THEN
                                (* インスタンス変数は容量いっぱい使う *)
                                VMW3686 := 12;
                              ELSE
                                (* 配列は要素数まで *)
                                VMW3686 := D0Z6;
                              END_IF;
                              (* **要素数 0 では 1 つも見ない。** 書いていない要素を値スロットと *)
                              (* して読むと、前に入っていた文字列のバイト列が型タグに見え、 *)
                              (* プールの外へ印を書きに行くことがある *)
                              (* 符号なしなので 0 - 1 が 65535 になるのも同じ理由で避ける *)
                              IF VMW3686 > 0 THEN
                                VMW3686 := VMW3686 - 1;
                                (* 要素は値スロットの並び。ルートと同じ手で印を付ける *)
                                FOR VMW3685 := 0 TO VMW3686 DO
                                  Z7 := VMW3684 + 4 + VMW3685 * 4;
                                  VMW3678 := D0Z7;
                                  IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                                    IF VMW3678 = 9 THEN
                                      (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                                      (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                                      Z6 := (D1Z7) * 52 + 6012;
                                      IF D1Z6 = 0 THEN
                                        D1Z6 := 8;
                                        VMW3680 := 1;
                                      END_IF;
                                      Z6 := (D2Z7) * 52 + 6012;
                                      IF D1Z6 = 0 THEN
                                        D1Z6 := 8;
                                        VMW3680 := 1;
                                      END_IF;
                                    ELSIF VMW3678 = 10 THEN
                                      (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                                      IF D1Z7 > 0 THEN
                                        Z6 := (D1Z7 - 1) * 52 + 6012;
                                        IF D1Z6 = 0 THEN
                                          D1Z6 := 10;
                                          VMW3680 := 1;
                                        END_IF;
                                      END_IF;
                                    ELSE
                                      (* 文字列と配列。値がそのままスロット番号 *)
                                      Z6 := (D1Z7) * 52 + 6012;
                                      IF D1Z6 = 0 THEN
                                        D1Z6 := VMW3678;
                                        VMW3680 := 1;
                                      END_IF;
                                    END_IF;
                                  END_IF;
                                END_FOR;
                              END_IF;
                            END_IF;
                          END_IF;
                        END_IF;
                      END_FOR;
                    END_IF;
                  END_FOR;
                  (* **印はここから空き表になる。** しおりを先頭へ戻す *)
                  VMW3687 := 0;
                  (* 借りた Z を返す *)
                  Z6 := VMW3681;
                  Z7 := VMW3682;
                  (* 空き表から配る。32 なら尽きた印 *)
                  VMW3677 := 32;
                  (* アドレスを載せる Z を 1 本借りる *)
                  VMW3681 := Z6;
                  (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
                  IF VMW3687 < 32 THEN
                    FOR VMW3676 := VMW3687 TO 31 DO
                      (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                      Z6 := VMW3676 * 52 + 6012;
                      (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                      IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                        VMW3677 := VMW3676;
                      END_IF;
                    END_FOR;
                  END_IF;
                  (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
                  VMW3687 := VMW3677 + 1;
                  (* 借りた Z を返す *)
                  Z6 := VMW3681;
                  IF VMW3677 >= 32 THEN
                    (* 全スロットが生きている。回収しても足りない *)
                    VMSTATUS := 3;
                    VMERROR := 10;
                    EXIT;
                  END_IF;
                END_IF;
              ELSE
                (* まだ順に渡せる *)
                VMW3677 := VMARRAYSP;
              END_IF;
              Z4 := VMW3677 * 52 + 6012;
              D0Z4 := Z5;
              (* 要素を埋める。引数が 2 つなら R[a+2]、1 つなら nil *)
              (* 要素数 0 では 1 つも見ない (0 - 1 が 65535 になるのも避ける) *)
              IF Z5 > 0 THEN
                Z6 := Z5 - 1;
                FOR Z7 := 0 TO Z6 DO
                  Z8 := Z7 * 4 + Z4 + 4;
                  IF VMOPERANDC = 2 THEN
                    VMSLOT[(Z8 - 4000) / 4].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA + 2].SLNUM;
                    VMSLOT[(Z8 - 4000) / 4].SLTAG := VMSLOT[VMREGSLOT + VMOPERANDA + 2].SLTAG;
                  ELSE
                    VMSLOT[(Z8 - 4000) / 4].SLNUM := 0;
                    VMSLOT[(Z8 - 4000) / 4].SLTAG := 1;
                  END_IF;
                END_FOR;
              END_IF;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(VMW3677);   (* スロット番号 *)
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 8;
              (* 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない *)
              IF VMW3677 = VMARRAYSP THEN
                VMARRAYSP := VMARRAYSP + 1;
              END_IF;
            END_IF;
          ELSE
            (* クラス番号を控える。R[a] はオブジェクトで上書きする *)
            Z8 := VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0;
            (* プールの空きスロットを決める *)
            IF VMARRAYSP >= 32 THEN
              (* 順に渡すぶんは尽きた。前の走査が残した空き表から配る *)
              (* 空き表から配る。32 なら尽きた印 *)
              VMW3677 := 32;
              (* アドレスを載せる Z を 1 本借りる *)
              VMW3681 := Z6;
              (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
              IF VMW3687 < 32 THEN
                FOR VMW3676 := VMW3687 TO 31 DO
                  (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                  Z6 := VMW3676 * 52 + 6012;
                  (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                  IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                    VMW3677 := VMW3676;
                  END_IF;
                END_FOR;
              END_IF;
              (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
              VMW3687 := VMW3677 + 1;
              (* 借りた Z を返す *)
              Z6 := VMW3681;
              IF VMW3677 >= 32 THEN
                (* 空き表も尽きた。**ここで初めて走査する** *)
                (* --- 回収 (使い切ったときだけ走る) --- *)
                (* アドレスを載せる Z を 2 本借りる。確保の場所ごとに空きが違う *)
                VMW3681 := Z6;
                VMW3682 := Z7;
                (* 印と走査済みを消す *)
                FOR VMW3676 := 0 TO 31 DO
                  Z6 := VMW3676 * 52 + 6012;
                  D1Z6 := 0;
                  D2Z6 := 0;
                END_FOR;
                (* ルート。レジスタ全 80 個と汎用グローバル 300 個 *)
                (* **窓ではなく物理的な全レジスタ。** 外側のフレームの値も生きている *)
                FOR VMW3676 := 0 TO 379 DO
                  IF VMW3676 < 80 THEN
                    Z7 := VMW3676 * 4 + 4076;
                  ELSE
                    Z7 := (VMW3676 - 80) * 4 + 4812;
                  END_IF;
                  VMW3678 := D0Z7;
                  IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                    IF VMW3678 = 9 THEN
                      (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                      (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                      Z6 := (D1Z7) * 52 + 6012;
                      IF D1Z6 = 0 THEN
                        D1Z6 := 8;
                        VMW3680 := 1;
                      END_IF;
                      Z6 := (D2Z7) * 52 + 6012;
                      IF D1Z6 = 0 THEN
                        D1Z6 := 8;
                        VMW3680 := 1;
                      END_IF;
                    ELSIF VMW3678 = 10 THEN
                      (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                      IF D1Z7 > 0 THEN
                        Z6 := (D1Z7 - 1) * 52 + 6012;
                        IF D1Z6 = 0 THEN
                          D1Z6 := 10;
                          VMW3680 := 1;
                        END_IF;
                      END_IF;
                    ELSE
                      (* 文字列と配列。値がそのままスロット番号 *)
                      Z6 := (D1Z7) * 52 + 6012;
                      IF D1Z6 = 0 THEN
                        D1Z6 := VMW3678;
                        VMW3680 := 1;
                      END_IF;
                    END_IF;
                  END_IF;
                END_FOR;
                (* 確保してレジスタへ書くまでのスロット。**まだどこからも届かない** *)
                (* 1 つの命令で 2 つ取るところ (ハッシュ) で要る。0 なら無し *)
                IF VMW3679 > 0 THEN
                  Z6 := (VMW3679 - 1) * 52 + 6012;
                  IF D1Z6 = 0 THEN
                    D1Z6 := 8;
                    VMW3680 := 1;
                  END_IF;
                END_IF;
                (* 到達性を伝播する。印の付いたスロットの中身も辿る *)
                (* **印が増えなくなったら空回りします。** 最悪 32 周 *)
                (* **BREAK は使いません。** 命令ループの BREAK と違って内側の FOR を *)
                (* 抜けるだけですが、エラーの BREAK と見分けが付かなくなります *)
                (* ルート走査で印が付いているので 1 周は回す *)
                VMW3680 := 1;
                FOR VMW3683 := 0 TO 31 DO
                  IF VMW3680 <> 0 THEN
                    VMW3680 := 0;
                    FOR VMW3676 := 0 TO 31 DO
                      Z6 := VMW3676 * 52 + 6012;
                      (* 見出しのアドレスを覚える。印を付けるときに Z6 が壊れる *)
                      VMW3684 := Z6;
                      VMW3678 := D1Z6;
                      IF VMW3678 <> 0 THEN
                        IF D2Z6 = 0 THEN
                          D2Z6 := 1;
                          (* 文字列の中身はバイト列。辿らない *)
                          IF VMW3678 <> 7 THEN
                            IF VMW3678 = 10 THEN
                              (* インスタンス変数は容量いっぱい使う *)
                              VMW3686 := 12;
                            ELSE
                              (* 配列は要素数まで *)
                              VMW3686 := D0Z6;
                            END_IF;
                            (* **要素数 0 では 1 つも見ない。** 書いていない要素を値スロットと *)
                            (* して読むと、前に入っていた文字列のバイト列が型タグに見え、 *)
                            (* プールの外へ印を書きに行くことがある *)
                            (* 符号なしなので 0 - 1 が 65535 になるのも同じ理由で避ける *)
                            IF VMW3686 > 0 THEN
                              VMW3686 := VMW3686 - 1;
                              (* 要素は値スロットの並び。ルートと同じ手で印を付ける *)
                              FOR VMW3685 := 0 TO VMW3686 DO
                                Z7 := VMW3684 + 4 + VMW3685 * 4;
                                VMW3678 := D0Z7;
                                IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                                  IF VMW3678 = 9 THEN
                                    (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                                    (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                                    Z6 := (D1Z7) * 52 + 6012;
                                    IF D1Z6 = 0 THEN
                                      D1Z6 := 8;
                                      VMW3680 := 1;
                                    END_IF;
                                    Z6 := (D2Z7) * 52 + 6012;
                                    IF D1Z6 = 0 THEN
                                      D1Z6 := 8;
                                      VMW3680 := 1;
                                    END_IF;
                                  ELSIF VMW3678 = 10 THEN
                                    (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                                    IF D1Z7 > 0 THEN
                                      Z6 := (D1Z7 - 1) * 52 + 6012;
                                      IF D1Z6 = 0 THEN
                                        D1Z6 := 10;
                                        VMW3680 := 1;
                                      END_IF;
                                    END_IF;
                                  ELSE
                                    (* 文字列と配列。値がそのままスロット番号 *)
                                    Z6 := (D1Z7) * 52 + 6012;
                                    IF D1Z6 = 0 THEN
                                      D1Z6 := VMW3678;
                                      VMW3680 := 1;
                                    END_IF;
                                  END_IF;
                                END_IF;
                              END_FOR;
                            END_IF;
                          END_IF;
                        END_IF;
                      END_IF;
                    END_FOR;
                  END_IF;
                END_FOR;
                (* **印はここから空き表になる。** しおりを先頭へ戻す *)
                VMW3687 := 0;
                (* 借りた Z を返す *)
                Z6 := VMW3681;
                Z7 := VMW3682;
                (* 空き表から配る。32 なら尽きた印 *)
                VMW3677 := 32;
                (* アドレスを載せる Z を 1 本借りる *)
                VMW3681 := Z6;
                (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
                IF VMW3687 < 32 THEN
                  FOR VMW3676 := VMW3687 TO 31 DO
                    (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                    Z6 := VMW3676 * 52 + 6012;
                    (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                    IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                      VMW3677 := VMW3676;
                    END_IF;
                  END_FOR;
                END_IF;
                (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
                VMW3687 := VMW3677 + 1;
                (* 借りた Z を返す *)
                Z6 := VMW3681;
                IF VMW3677 >= 32 THEN
                  (* 全スロットが生きている。回収しても足りない *)
                  VMSTATUS := 3;
                  VMERROR := 10;
                  EXIT;
                END_IF;
              END_IF;
            ELSE
              (* まだ順に渡せる *)
              VMW3677 := VMARRAYSP;
            END_IF;
            Z3 := VMW3677 * 52 + 6012;
            D0Z3 := Z8;   (* クラス番号 *)
            (* インスタンス変数は未代入 (TT_EMPTY) から始める *)
            Z4 := Z3 + 4;
            Z5 := Z4 + 47;
            FOR Z6 := Z4 TO Z5 DO
              D0Z6 := 0;
            END_FOR;
            (* **値は スロット + 1。** 0 は main なのでスロット 0 と区別が付かない *)
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(VMW3677) + 1;   (* スロット番号 + 1 *)
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 10;
            (* 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない *)
            IF VMW3677 = VMARRAYSP THEN
              VMARRAYSP := VMARRAYSP + 1;
            END_IF;
            (* initialize があれば呼ぶ。名前の ID はホストが load で書いている *)
            IF VMINITMETHODID <> 0 THEN
              Z3 := Z8 * 32 + VMINITMETHODID + 556 + Z9;
              Z5 := D0Z3;   (* initialize の irep *)
              IF Z5 <> 0 THEN
                IF VMFRAMESP >= 16 THEN
                  (* 呼び出しが深すぎる。PLC はメモリ固定なので上限で止めるしかない *)
                  VMSTATUS := 3;
                  VMERROR := 5;
                  EXIT;
                END_IF;
                (* 戻り先を積む *)
                Z3 := VMFRAMESP * 10 + 396 + Z9;
                D0Z3 := VMPC;
                D1Z3 := VMCURIREP;
                D2Z3 := VMREGBASE;
                D4Z3 := -1;
                D5Z3 := 5;
                (* レジスタ窓をずらす。呼ばれた側の R[0] が呼んだ側の R[a] *)
                VMREGBASE := VMREGBASE + VMOPERANDA * 4;
                D3Z3 := VMREGBASE;   (* このフレームの窓 (OP_GETUPVAR が見る) *)
                VMFRAMESP := VMFRAMESP + 1;
                VMCALLARGC := VMOPERANDC;
                VMCURIREP := Z5;
                (* IREP テーブルから実行中の irep の情報を写す *)
                Z1 := Z5 * 8 + VMIREPTABLE;
                VMCURBYTECODE := ZR0Z1;
                VMBYTECODELEN := ZR1Z1;
                VMCURPOOL := ZR2Z1;
                VMCURSYMBOLS := ZR3Z1;
                VMNREGS := ZR4Z1;
                (* レジスタ窓が領域からはみ出さないこと *)
                VMTEMP32 := VMREGBASE + VMNREGS * 4;
                IF VMTEMP32 > 396 THEN
                  VMSTATUS := 3;
                  VMERROR := 5;
                  EXIT;
                END_IF;
                VMPC := 0;
              END_IF;
            END_IF;
          END_IF;
        ELSIF (Z5 >= 29) AND (Z5 <= 31) THEN
          (* any? / all? / none? *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 9 THEN
            (* 鍵の配列の見出し。R[a] を書き換える前に読む *)
            Z4 := VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0;
            Z4 := Z4 * 52 + 6012;
            VMTEMP32BL := INT_TO_DINT(D0Z4);   (* 組の数 *)
            (* 組は常に真。打ち切る値が真の側だけ、空かどうかで分かれる *)
            IF Z5 = 29 THEN
              (* any?: 1 組でもあれば true、空なら false *)
              IF VMTEMP32BL = 0 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
              ELSE
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
              END_IF;
            END_IF;
            IF Z5 = 30 THEN
              (* all?: 組は真なので打ち切らない。常に true *)
              VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
              VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
            END_IF;
            IF Z5 = 31 THEN
              (* none?: 1 組でもあれば false、空なら true *)
              IF VMTEMP32BL = 0 THEN
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
              ELSE
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
              END_IF;
            END_IF;
          ELSE
            (* 配列は中身を 1 つずつ見ます。**恒等ブロックを渡したものとして** *)
            (* 反復に入れるので、フレームも判定もブロック付きと同じ道です *)
            (* スロットの見出し。R[a] を書き換える前に読む *)
            Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
            Z4 := Z4 * 52 + 6012;
            VMTEMP32BL := INT_TO_DINT(D0Z4);   (* 要素数 *)
            (* 0 から 要素数-1 まで (iteration_range のコレクションの枝と同じ) *)
            VMTEMP32L := 0;
            VMTEMP32BL := VMTEMP32BL - 1;
            IF VMTEMP32L <= VMTEMP32BL THEN
              IF VMFRAMESP >= 16 THEN
                (* 呼び出しが深すぎる。PLC はメモリ固定なので上限で止めるしかない *)
                VMSTATUS := 3;
                VMERROR := 5;
                EXIT;
              END_IF;
              (* 戻り先を積む *)
              Z3 := VMFRAMESP * 10 + 396 + Z9;
              D0Z3 := VMPC;
              D1Z3 := VMCURIREP;
              D2Z3 := VMREGBASE;
              D4Z3 := -1;
              D5Z3 := 1;
              (* レジスタ窓をずらす。呼ばれた側の R[0] が呼んだ側の R[a] *)
              VMREGBASE := VMREGBASE + VMOPERANDA * 4;
              D3Z3 := VMREGBASE;   (* このフレームの窓 (OP_GETUPVAR が見る) *)
              VMFRAMESP := VMFRAMESP + 1;
              (* **述語は渡す値を種別で分けません。** R[0] の型タグで決まるので、 *)
              (* 種別が持つのは「ブロックの値をどう使うか」だけです *)
              IF Z5 = 29 THEN
                D5Z3 := 6;
              END_IF;
              IF Z5 = 30 THEN
                D5Z3 := 7;
              END_IF;
              IF Z5 = 31 THEN
                D5Z3 := 8;
              END_IF;
              (* **恒等ブロックは最後の irep です。** 中身は `OP_RETURN R[1]` の *)
              (* 2 バイトだけで、ホストがブロック無しの述語を見つけたときだけ *)
              (* 足します (irep を 1 枠使うので、使わないプログラムでは出ません) *)
              Z6 := VMNUMIREPS - 1;   (* 本体の irep *)
              Z7 := -1;   (* 定義元は無い *)
              (* 反復の状態と定義元をフレームに書く (Z3 は push_frame が指したまま) *)
              D4Z3 := Z7;
              D6Z3 := VMTEMP32;
              D7Z3 := VMTEMP32HI;
              D8Z3 := VMTEMP32B;
              D9Z3 := VMTEMP32BHI;
              (* 渡す値と引数の数はどちらもフレームの種別で決まる。まとめて書く *)
              Z2 := 4 + VMREGBASE + 4000;
              IF D5Z3 = 4 THEN
                (* loop はブロックに何も渡さない。**引数の数だけ書く。** *)
                (* Ruby の loop { |i| } も i は nil で、ここでは未代入のまま *)
                VMCALLARGC := 0;
              ELSIF D5Z3 = 1 THEN
                (* times / upto は添字を渡す *)
                VMSLOT[(Z2 - 4000) / 4].SLNUM := VMTEMP32L;
                VMSLOT[(Z2 - 4000) / 4].SLTAG := 4;
                VMCALLARGC := 1;
              ELSIF D5Z3 = 9 THEN
                (* **Array.new も添字です。** R[0] が配列なので、下のコレクションの *)
                (* 枝に落ちると要素を渡してしまいます。種別で見分けます *)
                (* **旗を立てて 1 つの枝にまとめられません。** Z6 には移り先の irep が *)
                (* 載っていて、空いている Z が無いためです (3 行なので分けた方が安い) *)
                VMSLOT[(Z2 - 4000) / 4].SLNUM := VMTEMP32L;
                VMSLOT[(Z2 - 4000) / 4].SLTAG := 4;
                VMCALLARGC := 1;
              ELSE
                (* **残りはコレクションの反復です** (each / any? / all? / none?)。 *)
                (* 渡す値は種別ではなく **R[0] (レシーバ) の型タグ**で決まります。 *)
                (* 述語は配列とハッシュで種別を分けていないためです *)
                Z4 := 0 + VMREGBASE + 4000;   (* 窓をずらした後の R[0] がレシーバ *)
                IF VMSLOT[(Z4 - 4000) / 4].SLTAG = 9 THEN
                  (* ハッシュは鍵と値を渡す *)
                  Z7 := VMSLOTW[(Z4 - 4000) / 4].SLW0;   (* スロット番号 *)
                  Z7 := Z7 * 52 + 6012;
                  Z5 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  Z5 := Z5 * 4 + Z7 + 4;
                  VMSLOT[(Z2 - 4000) / 4].SLNUM := VMSLOT[(Z5 - 4000) / 4].SLNUM;
                  VMSLOT[(Z2 - 4000) / 4].SLTAG := VMSLOT[(Z5 - 4000) / 4].SLTAG;
                  Z2 := 2 * 4 + VMREGBASE + 4000;   (* R[2] に値 *)
                  Z7 := VMSLOTW[(Z4 - 4000) / 4].SLW1;   (* スロット番号 *)
                  Z7 := Z7 * 52 + 6012;
                  Z5 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  Z5 := Z5 * 4 + Z7 + 4;
                  VMSLOT[(Z2 - 4000) / 4].SLNUM := VMSLOT[(Z5 - 4000) / 4].SLNUM;
                  VMSLOT[(Z2 - 4000) / 4].SLTAG := VMSLOT[(Z5 - 4000) / 4].SLTAG;
                  VMCALLARGC := 2;
                ELSE
                  (* 配列はその位置の要素を渡す *)
                  (* **スロット番号は 2 つ目のスクラッチへ。** 1 つ目には反復の添字が *)
                  (* 載っていて、これから要素の位置を出すのに使う *)
                  VMTEMP32B := D1Z4;
                  VMTEMP32BHI := D2Z4;
                  Z7 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));   (* スロット番号 *)
                  Z7 := Z7 * 52 + 6012;
                  Z5 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  Z5 := Z5 * 4 + Z7 + 4;
                  VMSLOT[(Z2 - 4000) / 4].SLNUM := VMSLOT[(Z5 - 4000) / 4].SLNUM;
                  VMSLOT[(Z2 - 4000) / 4].SLTAG := VMSLOT[(Z5 - 4000) / 4].SLTAG;
                  VMCALLARGC := 1;
                END_IF;
              END_IF;
              VMCURIREP := Z6;
              (* IREP テーブルから実行中の irep の情報を写す *)
              Z1 := Z6 * 8 + VMIREPTABLE;
              VMCURBYTECODE := ZR0Z1;
              VMBYTECODELEN := ZR1Z1;
              VMCURPOOL := ZR2Z1;
              VMCURSYMBOLS := ZR3Z1;
              VMNREGS := ZR4Z1;
              (* レジスタ窓が領域からはみ出さないこと *)
              VMTEMP32 := VMREGBASE + VMNREGS * 4;
              IF VMTEMP32 > 396 THEN
                VMSTATUS := 3;
                VMERROR := 5;
                EXIT;
              END_IF;
              VMPC := 0;
            ELSE
              (* 空の配列。1 回も回らないのでここで答えが決まる *)
              IF Z5 = 29 THEN
                (* any?: 空なら false *)
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
              END_IF;
              IF Z5 = 30 THEN
                (* all?: 空なら true *)
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
              END_IF;
              IF Z5 = 31 THEN
                (* none?: 空なら true *)
                VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
                VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
              END_IF;
            END_IF;
          END_IF;
        ELSE
          (* 未対応のメソッド (ブロックを取るメソッドをブロック無しで呼んだ場合も含む) *)
          VMSTATUS := 3;
          VMERROR := 3;
          EXIT;
        END_IF;
      ELSE
        IF Z6 = 0 THEN
          (* 組み込みでもユーザー定義でもない *)
          VMSTATUS := 3;
          VMERROR := 3;
          EXIT;
        END_IF;
        (* 探索の行。レシーバのクラス (main は 0 行目) *)
        Z7 := 0;
        IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 13 THEN
          (* レシーバがクラスそのもの。クラスメソッドの行を引く *)
          Z3 := VMIREPTABLE + 31672 + VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0;
          Z7 := ZR0Z3;
          IF Z7 = 0 THEN
            (* このクラスに def self. が無い *)
            VMSTATUS := 3;
            VMERROR := 3;
            EXIT;
          END_IF;
        END_IF;
        IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 10 THEN
          (* オブジェクトは見出しのクラス番号。値は スロット + 1 (0 は main) *)
          IF VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0 <> 0 THEN
            Z7 := (VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0 - 1) * 52 + 6012;
            Z7 := D0Z7;
          END_IF;
        END_IF;
        Z7 := Z7 * 32;
        Z3 := Z7 + Z6 + 556 + Z9;
        Z5 := D0Z3;   (* 本体の irep 番号 *)
        IF Z5 = 0 THEN
          (* まだ def が実行されていない *)
          VMSTATUS := 3;
          VMERROR := 3;
          EXIT;
        END_IF;
        IF VMFRAMESP >= 16 THEN
          (* 呼び出しが深すぎる。PLC はメモリ固定なので上限で止めるしかない *)
          VMSTATUS := 3;
          VMERROR := 5;
          EXIT;
        END_IF;
        (* 戻り先を積む *)
        Z3 := VMFRAMESP * 10 + 396 + Z9;
        D0Z3 := VMPC;
        D1Z3 := VMCURIREP;
        D2Z3 := VMREGBASE;
        D4Z3 := -1;
        D5Z3 := 0;
        (* レジスタ窓をずらす。呼ばれた側の R[0] が呼んだ側の R[a] *)
        VMREGBASE := VMREGBASE + VMOPERANDA * 4;
        D3Z3 := VMREGBASE;   (* このフレームの窓 (OP_GETUPVAR が見る) *)
        VMFRAMESP := VMFRAMESP + 1;
        VMCALLARGC := VMOPERANDC;
        VMCURIREP := Z5;
        (* IREP テーブルから実行中の irep の情報を写す *)
        Z1 := Z5 * 8 + VMIREPTABLE;
        VMCURBYTECODE := ZR0Z1;
        VMBYTECODELEN := ZR1Z1;
        VMCURPOOL := ZR2Z1;
        VMCURSYMBOLS := ZR3Z1;
        VMNREGS := ZR4Z1;
        (* レジスタ窓が領域からはみ出さないこと *)
        VMTEMP32 := VMREGBASE + VMNREGS * 4;
        IF VMTEMP32 > 396 THEN
          VMSTATUS := 3;
          VMERROR := 5;
          EXIT;
        END_IF;
        VMPC := 0;
      END_IF;

    ELSIF VMCURRENTOPCODE = 48 THEN
      (* OP_SENDB (BBB): R[a].symbols[b](R[a+1]..) { ブロック } *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMOPERANDC := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      (* シンボル表参照 (4ワード/エントリ) *)
      Z3 := VMOPERANDB * 4 + VMCURSYMBOLS;
      Z5 := ZR0Z3;   (* メソッド番号 *)
      Z7 := Z3 + 2;
      Z8 := ZR0Z7;   (* 引数の数 *)
      Z7 := Z3 + 3;
      Z4 := ZR0Z7;   (* シンボル種別 *)
      IF Z4 <> 2 THEN
        VMSTATUS := 3;
        VMERROR := 3;
        EXIT;
      END_IF;
      (* ブロックを取るメソッドはレシーバの型で並んでいるため連続していない *)
      Z6 := 0;
      IF Z5 = 11 THEN
        Z6 := 1;
      END_IF;
      IF Z5 = 12 THEN
        Z6 := 1;
      END_IF;
      IF Z5 = 21 THEN
        Z6 := 1;
      END_IF;
      IF Z5 = 27 THEN
        Z6 := 1;
      END_IF;
      IF Z5 = 29 THEN
        Z6 := 1;
      END_IF;
      IF Z5 = 30 THEN
        Z6 := 1;
      END_IF;
      IF Z5 = 31 THEN
        Z6 := 1;
      END_IF;
      IF Z5 = 28 THEN
        Z6 := 1;
      END_IF;
      IF Z6 = 0 THEN
        (* ブロックを取らないメソッドにブロックを渡した *)
        VMSTATUS := 3;
        VMERROR := 3;
        EXIT;
      END_IF;
      (* **new だけ引数の数を突き合わせません** (ブロック無しと同じ理由) *)
      IF Z5 <> 28 THEN
        IF VMOPERANDC <> Z8 THEN
          VMSTATUS := 3;
          VMERROR := 3;
          EXIT;
        END_IF;
      END_IF;
      (* メソッド番号の区分ごとにレシーバのタグの範囲を見る (METHOD_RECEIVER_GROUPS) *)
      (* 3 未満 (!= と !) はどの型でも呼べる *)
      IF Z5 >= 3 THEN
        IF Z5 <= 17 THEN
          (* 数値 (タグ 4-5) *)
          IF (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG < 4) OR (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG > 5) THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
        ELSIF Z5 <= 19 THEN
          (* 文字列・配列・ハッシュ (タグ 7-9) *)
          IF (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG < 7) OR (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG > 9) THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
        ELSIF Z5 <= 20 THEN
          (* 整数・文字列・配列 (タグ 4-8) *)
          IF (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG < 4) OR (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG > 8) THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
        ELSIF Z5 <= 21 THEN
          (* 配列・ハッシュ (タグ 8-9) *)
          IF (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG < 8) OR (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG > 9) THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
        ELSIF Z5 <= 22 THEN
          (* 配列 (タグ 8) *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG <> 8 THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
        ELSIF Z5 <= 25 THEN
          (* ハッシュ (タグ 9) *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG <> 9 THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
        ELSIF Z5 <= 26 THEN
          (* デバイス参照 (タグ 11) *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG <> 11 THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
        ELSIF Z5 <= 27 THEN
          (* self (タグ 10) *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG <> 10 THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
        ELSIF Z5 <= 28 THEN
          (* クラス (タグ 13-14) *)
          IF (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG < 13) OR (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG > 14) THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
        ELSIF Z5 <= 31 THEN
          (* 配列・ハッシュ (タグ 8-9) *)
          IF (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG < 8) OR (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG > 9) THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
        ELSE
          (* 文字列 (タグ 7) *)
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG <> 7 THEN
            VMSTATUS := 3;
            VMERROR := 4;
            EXIT;
          END_IF;
        END_IF;
      END_IF;
      (* ブロックは引数の後ろ R[a + 引数の数 + 1] にある *)
      IF VMSLOT[VMREGSLOT + VMOPERANDA + VMOPERANDC + 1].SLTAG <> 12 THEN
        VMSTATUS := 3;
        VMERROR := 9;
        EXIT;
      END_IF;
      IF Z5 = 27 THEN
        (* loop は上限が無い。どちらも 0 にしておき、比較は種別で飛ばす *)
        VMTEMP32L := 0;
        VMTEMP32BL := 0;
      ELSIF Z5 = 11 THEN
        (* n.times は 0 から n-1 まで *)
        VMTEMP32L := 0;
        VMTEMP32BL := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM - 1;
      ELSIF Z5 = 28 THEN
        IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG <> 14 THEN
          VMSTATUS := 3;
          VMERROR := 4;
          EXIT;
        END_IF;
        IF VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0 <> 1 THEN
          VMSTATUS := 3;
          VMERROR := 4;
          EXIT;
        END_IF;
        (* **鍵は upto と分けます。** 同じ鍵だと「別の枝でアドレスを載せた」 *)
        (* で生成器が止まります (どちらも R[a+1] を見る別の枝) *)
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG <> 4 THEN
          VMSTATUS := 3;
          VMERROR := 4;
          EXIT;
        END_IF;
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM < 0 THEN
          VMSTATUS := 3;
          VMERROR := 4;
          EXIT;
        END_IF;
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM > 12 THEN
          (* 1 スロットに収まらない大きさ *)
          VMSTATUS := 3;
          VMERROR := 10;
          EXIT;
        END_IF;
        (* **要素数は Z8 に置きます。** Z5 はメソッド番号で、 *)
        (* この後の enter_iteration が種別を決めるのに読みます *)
        Z8 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM));   (* 要素数 *)
        (* プールの空きスロットを決める *)
        IF VMARRAYSP >= 32 THEN
          (* 順に渡すぶんは尽きた。前の走査が残した空き表から配る *)
          (* 空き表から配る。32 なら尽きた印 *)
          VMW3677 := 32;
          (* アドレスを載せる Z を 1 本借りる *)
          VMW3681 := Z6;
          (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
          IF VMW3687 < 32 THEN
            FOR VMW3676 := VMW3687 TO 31 DO
              (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
              Z6 := VMW3676 * 52 + 6012;
              (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
              IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                VMW3677 := VMW3676;
              END_IF;
            END_FOR;
          END_IF;
          (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
          VMW3687 := VMW3677 + 1;
          (* 借りた Z を返す *)
          Z6 := VMW3681;
          IF VMW3677 >= 32 THEN
            (* 空き表も尽きた。**ここで初めて走査する** *)
            (* --- 回収 (使い切ったときだけ走る) --- *)
            (* アドレスを載せる Z を 2 本借りる。確保の場所ごとに空きが違う *)
            VMW3681 := Z6;
            VMW3682 := Z7;
            (* 印と走査済みを消す *)
            FOR VMW3676 := 0 TO 31 DO
              Z6 := VMW3676 * 52 + 6012;
              D1Z6 := 0;
              D2Z6 := 0;
            END_FOR;
            (* ルート。レジスタ全 80 個と汎用グローバル 300 個 *)
            (* **窓ではなく物理的な全レジスタ。** 外側のフレームの値も生きている *)
            FOR VMW3676 := 0 TO 379 DO
              IF VMW3676 < 80 THEN
                Z7 := VMW3676 * 4 + 4076;
              ELSE
                Z7 := (VMW3676 - 80) * 4 + 4812;
              END_IF;
              VMW3678 := D0Z7;
              IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                IF VMW3678 = 9 THEN
                  (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                  (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                  Z6 := (D1Z7) * 52 + 6012;
                  IF D1Z6 = 0 THEN
                    D1Z6 := 8;
                    VMW3680 := 1;
                  END_IF;
                  Z6 := (D2Z7) * 52 + 6012;
                  IF D1Z6 = 0 THEN
                    D1Z6 := 8;
                    VMW3680 := 1;
                  END_IF;
                ELSIF VMW3678 = 10 THEN
                  (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                  IF D1Z7 > 0 THEN
                    Z6 := (D1Z7 - 1) * 52 + 6012;
                    IF D1Z6 = 0 THEN
                      D1Z6 := 10;
                      VMW3680 := 1;
                    END_IF;
                  END_IF;
                ELSE
                  (* 文字列と配列。値がそのままスロット番号 *)
                  Z6 := (D1Z7) * 52 + 6012;
                  IF D1Z6 = 0 THEN
                    D1Z6 := VMW3678;
                    VMW3680 := 1;
                  END_IF;
                END_IF;
              END_IF;
            END_FOR;
            (* 確保してレジスタへ書くまでのスロット。**まだどこからも届かない** *)
            (* 1 つの命令で 2 つ取るところ (ハッシュ) で要る。0 なら無し *)
            IF VMW3679 > 0 THEN
              Z6 := (VMW3679 - 1) * 52 + 6012;
              IF D1Z6 = 0 THEN
                D1Z6 := 8;
                VMW3680 := 1;
              END_IF;
            END_IF;
            (* 到達性を伝播する。印の付いたスロットの中身も辿る *)
            (* **印が増えなくなったら空回りします。** 最悪 32 周 *)
            (* **BREAK は使いません。** 命令ループの BREAK と違って内側の FOR を *)
            (* 抜けるだけですが、エラーの BREAK と見分けが付かなくなります *)
            (* ルート走査で印が付いているので 1 周は回す *)
            VMW3680 := 1;
            FOR VMW3683 := 0 TO 31 DO
              IF VMW3680 <> 0 THEN
                VMW3680 := 0;
                FOR VMW3676 := 0 TO 31 DO
                  Z6 := VMW3676 * 52 + 6012;
                  (* 見出しのアドレスを覚える。印を付けるときに Z6 が壊れる *)
                  VMW3684 := Z6;
                  VMW3678 := D1Z6;
                  IF VMW3678 <> 0 THEN
                    IF D2Z6 = 0 THEN
                      D2Z6 := 1;
                      (* 文字列の中身はバイト列。辿らない *)
                      IF VMW3678 <> 7 THEN
                        IF VMW3678 = 10 THEN
                          (* インスタンス変数は容量いっぱい使う *)
                          VMW3686 := 12;
                        ELSE
                          (* 配列は要素数まで *)
                          VMW3686 := D0Z6;
                        END_IF;
                        (* **要素数 0 では 1 つも見ない。** 書いていない要素を値スロットと *)
                        (* して読むと、前に入っていた文字列のバイト列が型タグに見え、 *)
                        (* プールの外へ印を書きに行くことがある *)
                        (* 符号なしなので 0 - 1 が 65535 になるのも同じ理由で避ける *)
                        IF VMW3686 > 0 THEN
                          VMW3686 := VMW3686 - 1;
                          (* 要素は値スロットの並び。ルートと同じ手で印を付ける *)
                          FOR VMW3685 := 0 TO VMW3686 DO
                            Z7 := VMW3684 + 4 + VMW3685 * 4;
                            VMW3678 := D0Z7;
                            IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                              IF VMW3678 = 9 THEN
                                (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                                (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                                Z6 := (D1Z7) * 52 + 6012;
                                IF D1Z6 = 0 THEN
                                  D1Z6 := 8;
                                  VMW3680 := 1;
                                END_IF;
                                Z6 := (D2Z7) * 52 + 6012;
                                IF D1Z6 = 0 THEN
                                  D1Z6 := 8;
                                  VMW3680 := 1;
                                END_IF;
                              ELSIF VMW3678 = 10 THEN
                                (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                                IF D1Z7 > 0 THEN
                                  Z6 := (D1Z7 - 1) * 52 + 6012;
                                  IF D1Z6 = 0 THEN
                                    D1Z6 := 10;
                                    VMW3680 := 1;
                                  END_IF;
                                END_IF;
                              ELSE
                                (* 文字列と配列。値がそのままスロット番号 *)
                                Z6 := (D1Z7) * 52 + 6012;
                                IF D1Z6 = 0 THEN
                                  D1Z6 := VMW3678;
                                  VMW3680 := 1;
                                END_IF;
                              END_IF;
                            END_IF;
                          END_FOR;
                        END_IF;
                      END_IF;
                    END_IF;
                  END_IF;
                END_FOR;
              END_IF;
            END_FOR;
            (* **印はここから空き表になる。** しおりを先頭へ戻す *)
            VMW3687 := 0;
            (* 借りた Z を返す *)
            Z6 := VMW3681;
            Z7 := VMW3682;
            (* 空き表から配る。32 なら尽きた印 *)
            VMW3677 := 32;
            (* アドレスを載せる Z を 1 本借りる *)
            VMW3681 := Z6;
            (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
            IF VMW3687 < 32 THEN
              FOR VMW3676 := VMW3687 TO 31 DO
                (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                Z6 := VMW3676 * 52 + 6012;
                (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                  VMW3677 := VMW3676;
                END_IF;
              END_FOR;
            END_IF;
            (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
            VMW3687 := VMW3677 + 1;
            (* 借りた Z を返す *)
            Z6 := VMW3681;
            IF VMW3677 >= 32 THEN
              (* 全スロットが生きている。回収しても足りない *)
              VMSTATUS := 3;
              VMERROR := 10;
              EXIT;
            END_IF;
          END_IF;
        ELSE
          (* まだ順に渡せる *)
          VMW3677 := VMARRAYSP;
        END_IF;
        Z4 := VMW3677 * 52 + 6012;
        D0Z4 := Z8;
        (* **先に nil で埋めます。** ブロックが途中で break しても、 *)
        (* 書いていない要素を値スロットとして読まれないようにするため *)
        IF Z8 > 0 THEN
          Z6 := Z8 - 1;
          FOR Z7 := 0 TO Z6 DO
            Z1 := Z7 * 4 + Z4 + 4;
            VMSLOT[(Z1 - 4000) / 4].SLNUM := 0;
            VMSLOT[(Z1 - 4000) / 4].SLTAG := 1;
          END_FOR;
        END_IF;
        (* **R[a] を配列で潰します。** これが呼び出しの値になり、 *)
        (* 反復の間は R[0] として書き込む先を引くのにも使います *)
        VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(VMW3677);   (* スロット番号 *)
        VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 8;
        (* 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない *)
        IF VMW3677 = VMARRAYSP THEN
          VMARRAYSP := VMARRAYSP + 1;
        END_IF;
        (* 0 から 要素数-1 まで。0 個なら 1 回も回らない *)
        VMTEMP32L := 0;
        VMTEMP32BL := INT_TO_DINT(Z8) - 1;
      ELSIF Z5 = 12 THEN
        (* a.upto(b) は a から b まで *)
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG <> 4 THEN
          VMSTATUS := 3;
          VMERROR := 4;
          EXIT;
        END_IF;
        VMTEMP32L := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM;
        VMTEMP32BL := VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM;
      ELSE
        (* **残りはコレクションの反復です** (each / any? / all? / none?)。 *)
        (* 0 から要素数-1 まで回り、数え方はどれも同じ *)
        (* ハッシュは組の数。どちらも Z5 (メソッド番号) を壊さない方で読む *)
        IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 9 THEN
          (* 鍵の配列の見出し。R[a] を書き換える前に読む *)
          Z4 := VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0;
          Z4 := Z4 * 52 + 6012;
          VMTEMP32BL := INT_TO_DINT(D0Z4);   (* 組の数 *)
        ELSE
          (* スロットの見出し。R[a] を書き換える前に読む *)
          Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
          Z4 := Z4 * 52 + 6012;
          VMTEMP32BL := INT_TO_DINT(D0Z4);   (* 要素数 *)
        END_IF;
        VMTEMP32L := 0;
        VMTEMP32BL := VMTEMP32BL - 1;
      END_IF;
      IF VMTEMP32L <= VMTEMP32BL THEN
        IF VMFRAMESP >= 16 THEN
          (* 呼び出しが深すぎる。PLC はメモリ固定なので上限で止めるしかない *)
          VMSTATUS := 3;
          VMERROR := 5;
          EXIT;
        END_IF;
        (* 戻り先を積む *)
        Z3 := VMFRAMESP * 10 + 396 + Z9;
        D0Z3 := VMPC;
        D1Z3 := VMCURIREP;
        D2Z3 := VMREGBASE;
        D4Z3 := -1;
        D5Z3 := 1;
        (* レジスタ窓をずらす。呼ばれた側の R[0] が呼んだ側の R[a] *)
        VMREGBASE := VMREGBASE + VMOPERANDA * 4;
        D3Z3 := VMREGBASE;   (* このフレームの窓 (OP_GETUPVAR が見る) *)
        VMFRAMESP := VMFRAMESP + 1;
        IF Z5 = 21 THEN
          (* each はブロックに添字ではなく要素を渡す *)
          (* ハッシュは鍵と値の 2 つを渡すので種別を分ける *)
          Z4 := 0 + VMREGBASE + 4000;   (* 窓をずらした後の R[0] がレシーバ *)
          IF VMSLOT[(Z4 - 4000) / 4].SLTAG = 9 THEN
            D5Z3 := 3;
          ELSE
            D5Z3 := 2;
          END_IF;
        END_IF;
        IF Z5 = 27 THEN
          (* loop は上限が無く、ブロックに渡す値も無い *)
          D5Z3 := 4;
        END_IF;
        (* **述語は渡す値を種別で分けません。** R[0] の型タグで決まるので、 *)
        (* 種別が持つのは「ブロックの値をどう使うか」だけです *)
        IF Z5 = 29 THEN
          D5Z3 := 6;
        END_IF;
        IF Z5 = 30 THEN
          D5Z3 := 7;
        END_IF;
        IF Z5 = 31 THEN
          D5Z3 := 8;
        END_IF;
        IF Z5 = 28 THEN
          (* Array.new はブロックの値を要素へ書く。渡すのは添字 *)
          D5Z3 := 9;
        END_IF;
        (* 窓をずらした後、ブロックは R[引数の数 + 1] にある *)
        Z2 := (VMOPERANDC + 1) * 4 + VMREGBASE + 4000;
        Z6 := D1Z2;   (* 本体の irep *)
        Z7 := D2Z2;   (* 定義元のフレーム *)
        (* 反復の状態と定義元をフレームに書く (Z3 は push_frame が指したまま) *)
        D4Z3 := Z7;
        D6Z3 := VMTEMP32;
        D7Z3 := VMTEMP32HI;
        D8Z3 := VMTEMP32B;
        D9Z3 := VMTEMP32BHI;
        (* 渡す値と引数の数はどちらもフレームの種別で決まる。まとめて書く *)
        Z2 := 4 + VMREGBASE + 4000;
        IF D5Z3 = 4 THEN
          (* loop はブロックに何も渡さない。**引数の数だけ書く。** *)
          (* Ruby の loop { |i| } も i は nil で、ここでは未代入のまま *)
          VMCALLARGC := 0;
        ELSIF D5Z3 = 1 THEN
          (* times / upto は添字を渡す *)
          VMSLOT[(Z2 - 4000) / 4].SLNUM := VMTEMP32L;
          VMSLOT[(Z2 - 4000) / 4].SLTAG := 4;
          VMCALLARGC := 1;
        ELSIF D5Z3 = 9 THEN
          (* **Array.new も添字です。** R[0] が配列なので、下のコレクションの *)
          (* 枝に落ちると要素を渡してしまいます。種別で見分けます *)
          (* **旗を立てて 1 つの枝にまとめられません。** Z6 には移り先の irep が *)
          (* 載っていて、空いている Z が無いためです (3 行なので分けた方が安い) *)
          VMSLOT[(Z2 - 4000) / 4].SLNUM := VMTEMP32L;
          VMSLOT[(Z2 - 4000) / 4].SLTAG := 4;
          VMCALLARGC := 1;
        ELSE
          (* **残りはコレクションの反復です** (each / any? / all? / none?)。 *)
          (* 渡す値は種別ではなく **R[0] (レシーバ) の型タグ**で決まります。 *)
          (* 述語は配列とハッシュで種別を分けていないためです *)
          Z4 := 0 + VMREGBASE + 4000;   (* 窓をずらした後の R[0] がレシーバ *)
          IF VMSLOT[(Z4 - 4000) / 4].SLTAG = 9 THEN
            (* ハッシュは鍵と値を渡す *)
            Z7 := VMSLOTW[(Z4 - 4000) / 4].SLW0;   (* スロット番号 *)
            Z7 := Z7 * 52 + 6012;
            Z5 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            Z5 := Z5 * 4 + Z7 + 4;
            VMSLOT[(Z2 - 4000) / 4].SLNUM := VMSLOT[(Z5 - 4000) / 4].SLNUM;
            VMSLOT[(Z2 - 4000) / 4].SLTAG := VMSLOT[(Z5 - 4000) / 4].SLTAG;
            Z2 := 2 * 4 + VMREGBASE + 4000;   (* R[2] に値 *)
            Z7 := VMSLOTW[(Z4 - 4000) / 4].SLW1;   (* スロット番号 *)
            Z7 := Z7 * 52 + 6012;
            Z5 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            Z5 := Z5 * 4 + Z7 + 4;
            VMSLOT[(Z2 - 4000) / 4].SLNUM := VMSLOT[(Z5 - 4000) / 4].SLNUM;
            VMSLOT[(Z2 - 4000) / 4].SLTAG := VMSLOT[(Z5 - 4000) / 4].SLTAG;
            VMCALLARGC := 2;
          ELSE
            (* 配列はその位置の要素を渡す *)
            (* **スロット番号は 2 つ目のスクラッチへ。** 1 つ目には反復の添字が *)
            (* 載っていて、これから要素の位置を出すのに使う *)
            VMTEMP32B := D1Z4;
            VMTEMP32BHI := D2Z4;
            Z7 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));   (* スロット番号 *)
            Z7 := Z7 * 52 + 6012;
            Z5 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            Z5 := Z5 * 4 + Z7 + 4;
            VMSLOT[(Z2 - 4000) / 4].SLNUM := VMSLOT[(Z5 - 4000) / 4].SLNUM;
            VMSLOT[(Z2 - 4000) / 4].SLTAG := VMSLOT[(Z5 - 4000) / 4].SLTAG;
            VMCALLARGC := 1;
          END_IF;
        END_IF;
        VMCURIREP := Z6;
        (* IREP テーブルから実行中の irep の情報を写す *)
        Z1 := Z6 * 8 + VMIREPTABLE;
        VMCURBYTECODE := ZR0Z1;
        VMBYTECODELEN := ZR1Z1;
        VMCURPOOL := ZR2Z1;
        VMCURSYMBOLS := ZR3Z1;
        VMNREGS := ZR4Z1;
        (* レジスタ窓が領域からはみ出さないこと *)
        VMTEMP32 := VMREGBASE + VMNREGS * 4;
        IF VMTEMP32 > 396 THEN
          VMSTATUS := 3;
          VMERROR := 5;
          EXIT;
        END_IF;
        VMPC := 0;
      ELSE
        (* 1 回も回らないとき。each / times / upto はレシーバがそのまま値になる *)
        (* **述語だけは答えを書きます。** 空の any? は false、all? と none? は *)
        (* true で、1 回も回らないのでフレームを積まずにここで決まります *)
        IF Z5 = 29 THEN
          (* any?: 空なら false *)
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
        END_IF;
        IF Z5 = 30 THEN
          (* all?: 空なら true *)
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
        END_IF;
        IF Z5 = 31 THEN
          (* none?: 空なら true *)
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
        END_IF;
      END_IF;

    ELSIF VMCURRENTOPCODE = 52 THEN
      (* OP_ENTER (W): 引数の数を検査し、残りのレジスタを空にする *)
      (* 24bit big-endian。16ビットに収まらないため上位バイトと下位2バイトに分ける *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      Z3 := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      Z4 := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := Z3 * 256 + Z4;   (* aspec の下位2バイト *)
      VMEXT2 := 0;
      (* 必須引数の数 = aspec >> 18。上位バイトを 4 で割った値と同じ *)
      Z3 := VMOPERANDA / 4;
      IF VMOPERANDA <> Z3 * 4 THEN
        (* 必須引数以外の指定 (省略可能・可変長・キーワード) は未対応 *)
        VMSTATUS := 3;
        VMERROR := 6;
        EXIT;
      END_IF;
      IF VMOPERANDB <> 0 THEN
        VMSTATUS := 3;
        VMERROR := 6;
        EXIT;
      END_IF;
      (* ブロックは引数の数を検査しない。Ruby は足りなければ nil、余れば捨てる *)
      (* (引数を書かないブロックでも times は 1 個渡す) *)
      Z4 := 0;
      IF VMFRAMESP > 0 THEN
        Z5 := (VMFRAMESP - 1) * 10 + 396 + Z9;
        IF D5Z5 >= 1 THEN
          Z4 := 1;
        END_IF;
      END_IF;
      IF Z4 = 0 THEN
        IF VMCALLARGC <> Z3 THEN
          (* 実引数の数が定義と違う *)
          VMSTATUS := 3;
          VMERROR := 6;
          EXIT;
        END_IF;
      END_IF;
      (* 引数の後ろのレジスタを空にする (未代入のローカル変数は偽になる) *)
      (* 受け取れなかった引数も空になる (Ruby の nil に相当) *)
      IF VMCALLARGC < Z3 THEN
        Z3 := VMCALLARGC;
      END_IF;
      Z4 := (Z3 + 1) * 4 + VMREGBASE + 4000;
      Z5 := VMNREGS * 4 + VMREGBASE + 4000 - 1;
      IF Z4 <= Z5 THEN
        FOR Z6 := Z4 TO Z5 DO
          D0Z6 := 0;
        END_FOR;
      END_IF;

    ELSIF VMCURRENTOPCODE = 56 THEN
      (* OP_RETURN (B): R[b] を返して呼び出し元へ (トップレベルでは VM 停止) *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      IF VMFRAMESP = 0 THEN
        (* トップレベルの return は VM 停止 *)
        VMSTATUS := 2;
        EXIT;
      ELSE
        Z3 := (VMFRAMESP - 1) * 10 + 396 + Z9;
        (* **new は戻り値を写さない。** R[0] に残っているのは確保した *)
        (* オブジェクトで、それがそのまま Counter.new の値になる *)
        IF D5Z3 = 5 THEN
          VMFRAMESP := VMFRAMESP - 1;
          (* 外した段がそのまま戻り先。減らした後なので top_frame_expr ではない *)
          Z3 := VMFRAMESP * 10 + 396 + Z9;
          VMPC := D0Z3;
          Z5 := D1Z3;
          VMREGBASE := D2Z3;
          VMCURIREP := Z5;
          (* IREP テーブルから実行中の irep の情報を写す *)
          Z1 := Z5 * 8 + VMIREPTABLE;
          VMCURBYTECODE := ZR0Z1;
          VMBYTECODELEN := ZR1Z1;
          VMCURPOOL := ZR2Z1;
          VMCURSYMBOLS := ZR3Z1;
          VMNREGS := ZR4Z1;
        ELSE
          IF D5Z3 >= 1 THEN
            IF D5Z3 = 9 THEN
              Z4 := 0 + VMREGBASE + 4000;   (* 窓をずらした後の R[0] が配列 *)
              VMTEMP32B := D1Z4;
              VMTEMP32BHI := D2Z4;
              Z2 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL)) * 52 + 6012;
              VMTEMP32 := D6Z3;
              VMTEMP32HI := D7Z3;
              Z2 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L)) * 4 + Z2 + 4;
              VMSLOT[(Z2 - 4000) / 4].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM;
              VMSLOT[(Z2 - 4000) / 4].SLTAG := VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG;
            END_IF;
            VMPREDSTOP := 0;
            IF D5Z3 >= 6 THEN
              (* **鍵と Z の両方を分けます。** 鍵が同じだと「別の枝でアドレスを *)
              (* 載せた」で生成器が止まり (ふつうの return も同じ場所を使う)、 *)
              (* **Z が同じだと黙って後の方だけが残ります。** 既定は [:reg, :a] *)
              (* 以外すべて Z2 なので、ここは Z1 を名指しします。Z1 はこの時点で *)
              (* 命令の取り出しを終えていて空いています (Z3 はフレーム) *)
              IF D5Z3 = 6 THEN
                (* any?: ブロックの値が真なら打ち切って true を返す *)
                IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG > 2 THEN
                  VMSLOT[VMREGSLOT + 0].SLNUM := 1;
                  VMSLOT[VMREGSLOT + 0].SLTAG := 3;
                  VMPREDSTOP := 1;
                END_IF;
              END_IF;
              IF D5Z3 = 7 THEN
                (* all?: ブロックの値が偽なら打ち切って false を返す *)
                IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG <= 2 THEN
                  VMSLOT[VMREGSLOT + 0].SLNUM := 0;
                  VMSLOT[VMREGSLOT + 0].SLTAG := 2;
                  VMPREDSTOP := 1;
                END_IF;
              END_IF;
              IF D5Z3 = 8 THEN
                (* none?: ブロックの値が真なら打ち切って false を返す *)
                IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG > 2 THEN
                  VMSLOT[VMREGSLOT + 0].SLNUM := 0;
                  VMSLOT[VMREGSLOT + 0].SLTAG := 2;
                  VMPREDSTOP := 1;
                END_IF;
              END_IF;
            END_IF;
            VMTEMP32 := D6Z3;
            VMTEMP32HI := D7Z3;
            VMTEMP32L := VMTEMP32L + 1;
            IF D5Z3 = 4 THEN
              (* loop は上限が無い。**break でしか終わらない。** *)
              (* 上限に合わせて必ず次の回へ入れる (添字は数えないので 0 のまま) *)
              VMTEMP32B := D8Z3;
              VMTEMP32BHI := D9Z3;
              VMTEMP32L := VMTEMP32BL;
            END_IF;
            IF VMPREDSTOP <> 0 THEN
              (* 述語が答えを出した。残りは見ずに終わらせる *)
              VMTEMP32B := D8Z3;
              VMTEMP32BHI := D9Z3;
              VMTEMP32L := VMTEMP32BL + 1;
            END_IF;
            VMTEMP32B := D8Z3;
            VMTEMP32BHI := D9Z3;
            IF VMTEMP32L <= VMTEMP32BL THEN
              (* 次の回。PC を 0 に戻し、ブロックの引数を更新するだけ *)
              (* irep もレジスタ窓もそのまま使い回す *)
              D6Z3 := VMTEMP32;
              D7Z3 := VMTEMP32HI;
              Z2 := 4 + VMREGBASE + 4000;
              IF D5Z3 = 4 THEN
                (* loop はブロックに何も渡さない。**引数の数だけ書く。** *)
                (* Ruby の loop { |i| } も i は nil で、ここでは未代入のまま *)
                VMCALLARGC := 0;
              ELSIF D5Z3 = 1 THEN
                (* times / upto は添字を渡す *)
                VMSLOT[(Z2 - 4000) / 4].SLNUM := VMTEMP32L;
                VMSLOT[(Z2 - 4000) / 4].SLTAG := 4;
                VMCALLARGC := 1;
              ELSIF D5Z3 = 9 THEN
                (* **Array.new も添字です。** R[0] が配列なので、下のコレクションの *)
                (* 枝に落ちると要素を渡してしまいます。種別で見分けます *)
                (* **旗を立てて 1 つの枝にまとめられません。** Z6 には移り先の irep が *)
                (* 載っていて、空いている Z が無いためです (3 行なので分けた方が安い) *)
                VMSLOT[(Z2 - 4000) / 4].SLNUM := VMTEMP32L;
                VMSLOT[(Z2 - 4000) / 4].SLTAG := 4;
                VMCALLARGC := 1;
              ELSE
                (* **残りはコレクションの反復です** (each / any? / all? / none?)。 *)
                (* 渡す値は種別ではなく **R[0] (レシーバ) の型タグ**で決まります。 *)
                (* 述語は配列とハッシュで種別を分けていないためです *)
                Z4 := 0 + VMREGBASE + 4000;   (* 窓をずらした後の R[0] がレシーバ *)
                IF VMSLOT[(Z4 - 4000) / 4].SLTAG = 9 THEN
                  (* ハッシュは鍵と値を渡す *)
                  Z7 := VMSLOTW[(Z4 - 4000) / 4].SLW0;   (* スロット番号 *)
                  Z7 := Z7 * 52 + 6012;
                  Z5 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  Z5 := Z5 * 4 + Z7 + 4;
                  VMSLOT[(Z2 - 4000) / 4].SLNUM := VMSLOT[(Z5 - 4000) / 4].SLNUM;
                  VMSLOT[(Z2 - 4000) / 4].SLTAG := VMSLOT[(Z5 - 4000) / 4].SLTAG;
                  Z2 := 2 * 4 + VMREGBASE + 4000;   (* R[2] に値 *)
                  Z7 := VMSLOTW[(Z4 - 4000) / 4].SLW1;   (* スロット番号 *)
                  Z7 := Z7 * 52 + 6012;
                  Z5 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  Z5 := Z5 * 4 + Z7 + 4;
                  VMSLOT[(Z2 - 4000) / 4].SLNUM := VMSLOT[(Z5 - 4000) / 4].SLNUM;
                  VMSLOT[(Z2 - 4000) / 4].SLTAG := VMSLOT[(Z5 - 4000) / 4].SLTAG;
                  VMCALLARGC := 2;
                ELSE
                  (* 配列はその位置の要素を渡す *)
                  (* **スロット番号は 2 つ目のスクラッチへ。** 1 つ目には反復の添字が *)
                  (* 載っていて、これから要素の位置を出すのに使う *)
                  VMTEMP32B := D1Z4;
                  VMTEMP32BHI := D2Z4;
                  Z7 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));   (* スロット番号 *)
                  Z7 := Z7 * 52 + 6012;
                  Z5 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
                  Z5 := Z5 * 4 + Z7 + 4;
                  VMSLOT[(Z2 - 4000) / 4].SLNUM := VMSLOT[(Z5 - 4000) / 4].SLNUM;
                  VMSLOT[(Z2 - 4000) / 4].SLTAG := VMSLOT[(Z5 - 4000) / 4].SLTAG;
                  VMCALLARGC := 1;
                END_IF;
              END_IF;
              VMPC := 0;
            ELSE
              (* 反復の終わり。R[0] にはレシーバが残っており、それが呼び出しの値になる *)
              (* **述語だけは R[0] を答えに書き換えます。** 打ち切ったときは *)
              (* predicate_decision が書いてあるので、尽きたときだけここで書く *)
              IF VMPREDSTOP = 0 THEN
                IF D5Z3 >= 6 THEN
                  IF D5Z3 = 6 THEN
                    (* any?: 尽きたら false *)
                    VMSLOT[VMREGSLOT + 0].SLNUM := 0;
                    VMSLOT[VMREGSLOT + 0].SLTAG := 2;
                  END_IF;
                  IF D5Z3 = 7 THEN
                    (* all?: 尽きたら true *)
                    VMSLOT[VMREGSLOT + 0].SLNUM := 1;
                    VMSLOT[VMREGSLOT + 0].SLTAG := 3;
                  END_IF;
                  IF D5Z3 = 8 THEN
                    (* none?: 尽きたら true *)
                    VMSLOT[VMREGSLOT + 0].SLNUM := 1;
                    VMSLOT[VMREGSLOT + 0].SLTAG := 3;
                  END_IF;
                END_IF;
              END_IF;
              VMFRAMESP := VMFRAMESP - 1;
              (* 外した段がそのまま戻り先。減らした後なので top_frame_expr ではない *)
              Z3 := VMFRAMESP * 10 + 396 + Z9;
              VMPC := D0Z3;
              Z5 := D1Z3;
              VMREGBASE := D2Z3;
              VMCURIREP := Z5;
              (* IREP テーブルから実行中の irep の情報を写す *)
              Z1 := Z5 * 8 + VMIREPTABLE;
              VMCURBYTECODE := ZR0Z1;
              VMBYTECODELEN := ZR1Z1;
              VMCURPOOL := ZR2Z1;
              VMCURSYMBOLS := ZR3Z1;
              VMNREGS := ZR4Z1;
            END_IF;
          ELSE
            (* R[a] を R[0] へ写す。R[0] は呼んだ側の R[a] と同じ場所なので *)
            (* これで戻り値が呼び出し元から見える位置に入る *)
            VMSLOT[VMREGSLOT + 0].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM;
            VMSLOT[VMREGSLOT + 0].SLTAG := VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG;
            VMFRAMESP := VMFRAMESP - 1;
            (* 外した段がそのまま戻り先。減らした後なので top_frame_expr ではない *)
            Z3 := VMFRAMESP * 10 + 396 + Z9;
            VMPC := D0Z3;
            Z5 := D1Z3;
            VMREGBASE := D2Z3;
            VMCURIREP := Z5;
            (* IREP テーブルから実行中の irep の情報を写す *)
            Z1 := Z5 * 8 + VMIREPTABLE;
            VMCURBYTECODE := ZR0Z1;
            VMBYTECODELEN := ZR1Z1;
            VMCURPOOL := ZR2Z1;
            VMCURSYMBOLS := ZR3Z1;
            VMNREGS := ZR4Z1;
          END_IF;
        END_IF;
      END_IF;

    ELSIF VMCURRENTOPCODE = 58 THEN
      (* OP_BREAK (B): 反復を打ち切って R[a] を返す *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      IF VMFRAMESP = 0 THEN
        (* 反復の外での break *)
        VMSTATUS := 3;
        VMERROR := 9;
        EXIT;
      END_IF;
      Z3 := (VMFRAMESP - 1) * 10 + 396 + Z9;
      IF D5Z3 < 1 THEN
        VMSTATUS := 3;
        VMERROR := 9;
        EXIT;
      END_IF;
      (* break の値を R[0] へ。R[0] は呼んだ側の R[a] と同じ場所 *)
      VMSLOT[VMREGSLOT + 0].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM;
      VMSLOT[VMREGSLOT + 0].SLTAG := VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG;
      VMFRAMESP := VMFRAMESP - 1;
      (* 外した段がそのまま戻り先。減らした後なので top_frame_expr ではない *)
      Z3 := VMFRAMESP * 10 + 396 + Z9;
      VMPC := D0Z3;
      Z5 := D1Z3;
      VMREGBASE := D2Z3;
      VMCURIREP := Z5;
      (* IREP テーブルから実行中の irep の情報を写す *)
      Z1 := Z5 * 8 + VMIREPTABLE;
      VMCURBYTECODE := ZR0Z1;
      VMBYTECODELEN := ZR1Z1;
      VMCURPOOL := ZR2Z1;
      VMCURSYMBOLS := ZR3Z1;
      VMNREGS := ZR4Z1;

    ELSIF VMCURRENTOPCODE = 60 THEN
      (* OP_ADD (B): R[a] = R[a] + R[a+1] *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 5 THEN
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 5 THEN
          VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM + VMSLOTF[VMREGSLOT + VMOPERANDA + 1].SLNUM;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
        ELSE
          VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM + DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM);
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
        END_IF;
      ELSE
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 5 THEN
          VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM) + VMSLOTF[VMREGSLOT + VMOPERANDA + 1].SLNUM;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
        ELSE
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 7 THEN
            (* プールの空きスロットを決める *)
            IF VMARRAYSP >= 32 THEN
              (* 順に渡すぶんは尽きた。前の走査が残した空き表から配る *)
              (* 空き表から配る。32 なら尽きた印 *)
              VMW3677 := 32;
              (* アドレスを載せる Z を 1 本借りる *)
              VMW3681 := Z6;
              (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
              IF VMW3687 < 32 THEN
                FOR VMW3676 := VMW3687 TO 31 DO
                  (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                  Z6 := VMW3676 * 52 + 6012;
                  (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                  IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                    VMW3677 := VMW3676;
                  END_IF;
                END_FOR;
              END_IF;
              (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
              VMW3687 := VMW3677 + 1;
              (* 借りた Z を返す *)
              Z6 := VMW3681;
              IF VMW3677 >= 32 THEN
                (* 空き表も尽きた。**ここで初めて走査する** *)
                (* --- 回収 (使い切ったときだけ走る) --- *)
                (* アドレスを載せる Z を 2 本借りる。確保の場所ごとに空きが違う *)
                VMW3681 := Z6;
                VMW3682 := Z7;
                (* 印と走査済みを消す *)
                FOR VMW3676 := 0 TO 31 DO
                  Z6 := VMW3676 * 52 + 6012;
                  D1Z6 := 0;
                  D2Z6 := 0;
                END_FOR;
                (* ルート。レジスタ全 80 個と汎用グローバル 300 個 *)
                (* **窓ではなく物理的な全レジスタ。** 外側のフレームの値も生きている *)
                FOR VMW3676 := 0 TO 379 DO
                  IF VMW3676 < 80 THEN
                    Z7 := VMW3676 * 4 + 4076;
                  ELSE
                    Z7 := (VMW3676 - 80) * 4 + 4812;
                  END_IF;
                  VMW3678 := D0Z7;
                  IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                    IF VMW3678 = 9 THEN
                      (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                      (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                      Z6 := (D1Z7) * 52 + 6012;
                      IF D1Z6 = 0 THEN
                        D1Z6 := 8;
                        VMW3680 := 1;
                      END_IF;
                      Z6 := (D2Z7) * 52 + 6012;
                      IF D1Z6 = 0 THEN
                        D1Z6 := 8;
                        VMW3680 := 1;
                      END_IF;
                    ELSIF VMW3678 = 10 THEN
                      (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                      IF D1Z7 > 0 THEN
                        Z6 := (D1Z7 - 1) * 52 + 6012;
                        IF D1Z6 = 0 THEN
                          D1Z6 := 10;
                          VMW3680 := 1;
                        END_IF;
                      END_IF;
                    ELSE
                      (* 文字列と配列。値がそのままスロット番号 *)
                      Z6 := (D1Z7) * 52 + 6012;
                      IF D1Z6 = 0 THEN
                        D1Z6 := VMW3678;
                        VMW3680 := 1;
                      END_IF;
                    END_IF;
                  END_IF;
                END_FOR;
                (* 確保してレジスタへ書くまでのスロット。**まだどこからも届かない** *)
                (* 1 つの命令で 2 つ取るところ (ハッシュ) で要る。0 なら無し *)
                IF VMW3679 > 0 THEN
                  Z6 := (VMW3679 - 1) * 52 + 6012;
                  IF D1Z6 = 0 THEN
                    D1Z6 := 8;
                    VMW3680 := 1;
                  END_IF;
                END_IF;
                (* 到達性を伝播する。印の付いたスロットの中身も辿る *)
                (* **印が増えなくなったら空回りします。** 最悪 32 周 *)
                (* **BREAK は使いません。** 命令ループの BREAK と違って内側の FOR を *)
                (* 抜けるだけですが、エラーの BREAK と見分けが付かなくなります *)
                (* ルート走査で印が付いているので 1 周は回す *)
                VMW3680 := 1;
                FOR VMW3683 := 0 TO 31 DO
                  IF VMW3680 <> 0 THEN
                    VMW3680 := 0;
                    FOR VMW3676 := 0 TO 31 DO
                      Z6 := VMW3676 * 52 + 6012;
                      (* 見出しのアドレスを覚える。印を付けるときに Z6 が壊れる *)
                      VMW3684 := Z6;
                      VMW3678 := D1Z6;
                      IF VMW3678 <> 0 THEN
                        IF D2Z6 = 0 THEN
                          D2Z6 := 1;
                          (* 文字列の中身はバイト列。辿らない *)
                          IF VMW3678 <> 7 THEN
                            IF VMW3678 = 10 THEN
                              (* インスタンス変数は容量いっぱい使う *)
                              VMW3686 := 12;
                            ELSE
                              (* 配列は要素数まで *)
                              VMW3686 := D0Z6;
                            END_IF;
                            (* **要素数 0 では 1 つも見ない。** 書いていない要素を値スロットと *)
                            (* して読むと、前に入っていた文字列のバイト列が型タグに見え、 *)
                            (* プールの外へ印を書きに行くことがある *)
                            (* 符号なしなので 0 - 1 が 65535 になるのも同じ理由で避ける *)
                            IF VMW3686 > 0 THEN
                              VMW3686 := VMW3686 - 1;
                              (* 要素は値スロットの並び。ルートと同じ手で印を付ける *)
                              FOR VMW3685 := 0 TO VMW3686 DO
                                Z7 := VMW3684 + 4 + VMW3685 * 4;
                                VMW3678 := D0Z7;
                                IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                                  IF VMW3678 = 9 THEN
                                    (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                                    (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                                    Z6 := (D1Z7) * 52 + 6012;
                                    IF D1Z6 = 0 THEN
                                      D1Z6 := 8;
                                      VMW3680 := 1;
                                    END_IF;
                                    Z6 := (D2Z7) * 52 + 6012;
                                    IF D1Z6 = 0 THEN
                                      D1Z6 := 8;
                                      VMW3680 := 1;
                                    END_IF;
                                  ELSIF VMW3678 = 10 THEN
                                    (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                                    IF D1Z7 > 0 THEN
                                      Z6 := (D1Z7 - 1) * 52 + 6012;
                                      IF D1Z6 = 0 THEN
                                        D1Z6 := 10;
                                        VMW3680 := 1;
                                      END_IF;
                                    END_IF;
                                  ELSE
                                    (* 文字列と配列。値がそのままスロット番号 *)
                                    Z6 := (D1Z7) * 52 + 6012;
                                    IF D1Z6 = 0 THEN
                                      D1Z6 := VMW3678;
                                      VMW3680 := 1;
                                    END_IF;
                                  END_IF;
                                END_IF;
                              END_FOR;
                            END_IF;
                          END_IF;
                        END_IF;
                      END_IF;
                    END_FOR;
                  END_IF;
                END_FOR;
                (* **印はここから空き表になる。** しおりを先頭へ戻す *)
                VMW3687 := 0;
                (* 借りた Z を返す *)
                Z6 := VMW3681;
                Z7 := VMW3682;
                (* 空き表から配る。32 なら尽きた印 *)
                VMW3677 := 32;
                (* アドレスを載せる Z を 1 本借りる *)
                VMW3681 := Z6;
                (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
                IF VMW3687 < 32 THEN
                  FOR VMW3676 := VMW3687 TO 31 DO
                    (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                    Z6 := VMW3676 * 52 + 6012;
                    (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                    IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                      VMW3677 := VMW3676;
                    END_IF;
                  END_FOR;
                END_IF;
                (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
                VMW3687 := VMW3677 + 1;
                (* 借りた Z を返す *)
                Z6 := VMW3681;
                IF VMW3677 >= 32 THEN
                  (* 全スロットが生きている。回収しても足りない *)
                  VMSTATUS := 3;
                  VMERROR := 10;
                  EXIT;
                END_IF;
              END_IF;
            ELSE
              (* まだ順に渡せる *)
              VMW3677 := VMARRAYSP;
            END_IF;
            Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
            Z4 := Z4 * 52 + 6012;
            VMTEMP32L := INT_TO_DINT(D0Z4);
            Z5 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM));
            Z5 := Z5 * 52 + 6012;
            VMTEMP32BL := INT_TO_DINT(D0Z5);
            (* 1 スロットに収まること *)
            Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L)) + WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
            IF Z6 > 96 THEN
              VMSTATUS := 3;
              VMERROR := 10;
              EXIT;
            END_IF;
            (* 新しいスロットへ左側をワード単位で写す。並びが同じなのでそのまま *)
            Z3 := VMW3677 * 52 + 6012;
            D0Z3 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            VMSTRLIMIT := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L)) + 1;
            VMSTRLIMIT := VMSTRLIMIT / 2;
            IF VMSTRLIMIT > 0 THEN
              VMSTRLIMIT := VMSTRLIMIT - 1;
              FOR VMSTRINDEX := 0 TO VMSTRLIMIT DO
                Z7 := VMSTRINDEX + Z4 + 4;
                Z8 := VMSTRINDEX + Z3 + 4;
                D0Z8 := D0Z7;
              END_FOR;
            END_IF;
            (* 右側を継ぎ足す。Z4 を継ぎ足す元にする *)
            Z4 := Z5;
            IF VMTEMP32BL > 0 THEN
              Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
              Z6 := Z6 - 1;
              FOR Z5 := 0 TO Z6 DO
                (* 継ぎ足す元のバイトを 1 つ取り出す *)
                Z7 := Z5 / 2;
                Z8 := Z7 + Z4 + 4;
                Z8 := D0Z8;
                Z7 := Z7 * 2;
                IF Z5 = Z7 THEN
                  (* 偶数の位置は上位バイト *)
                  VMDISPATCH := Z8 / 256;
                  Z8 := Z8 - VMDISPATCH * 256;
                  IF Z8 < 0 THEN
                    VMDISPATCH := VMDISPATCH - 1;
                  END_IF;
                  IF VMDISPATCH < 0 THEN
                    VMDISPATCH := VMDISPATCH + 256;
                  END_IF;
                  Z8 := VMDISPATCH;
                ELSE
                  (* 奇数の位置は下位バイト *)
                  Z7 := Z8 / 256;
                  Z8 := Z8 - Z7 * 256;
                  IF Z8 < 0 THEN
                    Z8 := Z8 + 256;
                  END_IF;
                END_IF;
                (* 書き先の位置 (継ぎ足す先の長さ + 何バイト目か) *)
                VMSTRTEMP := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L)) + Z5;
                Z7 := VMSTRTEMP;
                Z7 := Z7 / 2;
                Z7 := Z7 + Z3 + 4;
                VMSTRLIMIT := VMSTRTEMP / 2;
                VMSTRLIMIT := VMSTRLIMIT * 2;
                IF VMSTRTEMP = VMSTRLIMIT THEN
                  (* 偶数。下位バイトは 0 にしておく (次のバイトか詰め物が入る) *)
                  D0Z7 := Z8 * 256;
                ELSE
                  (* 奇数。上位バイトを残して下位に入れる *)
                  VMSTRLIMIT := D0Z7;
                  VMDISPATCH := VMSTRLIMIT / 256;
                  VMSTRLIMIT := VMSTRLIMIT - VMDISPATCH * 256;
                  IF VMSTRLIMIT < 0 THEN
                    VMDISPATCH := VMDISPATCH - 1;
                  END_IF;
                  IF VMDISPATCH < 0 THEN
                    VMDISPATCH := VMDISPATCH + 256;
                  END_IF;
                  VMSTRLIMIT := VMDISPATCH;
                  D0Z7 := VMSTRLIMIT * 256 + Z8;
                END_IF;
              END_FOR;
            END_IF;
            (* 長さを更新する *)
            VMTEMP32L := VMTEMP32L + VMTEMP32BL;
            D0Z3 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(VMW3677);   (* スロット番号 *)
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 7;
            (* 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない *)
            IF VMW3677 = VMARRAYSP THEN
              VMARRAYSP := VMARRAYSP + 1;
            END_IF;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM + VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          END_IF;
        END_IF;
      END_IF;

    ELSE
      (* 未知のオペコード: エラー *)
      VMSTATUS := 3;
      VMERROR := VMCURRENTOPCODE;
      EXIT;

    END_IF;
  ELSIF VMCURRENTOPCODE <= 69 THEN
    (* オペコード 0x3D - 0x45 *)
    IF VMCURRENTOPCODE = 61 THEN
      (* OP_ADDI (BB): R[a] = R[a] + b *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMEXT2 := 0;
      IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 5 THEN
        VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM + INT_TO_REAL(VMOPERANDB);
        VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
      ELSE
        VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM + INT_TO_DINT(VMOPERANDB);
        VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
      END_IF;

    ELSIF VMCURRENTOPCODE = 62 THEN
      (* OP_SUB (B): R[a] = R[a] - R[a+1] *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 5 THEN
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 5 THEN
          VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM - VMSLOTF[VMREGSLOT + VMOPERANDA + 1].SLNUM;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
        ELSE
          VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM - DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM);
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
        END_IF;
      ELSE
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 5 THEN
          VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM) - VMSLOTF[VMREGSLOT + VMOPERANDA + 1].SLNUM;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
        ELSE
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM - VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
        END_IF;
      END_IF;

    ELSIF VMCURRENTOPCODE = 63 THEN
      (* OP_SUBI (BB): R[a] = R[a] - b *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMEXT2 := 0;
      IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 5 THEN
        VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM - INT_TO_REAL(VMOPERANDB);
        VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
      ELSE
        VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM - INT_TO_DINT(VMOPERANDB);
        VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
      END_IF;

    ELSIF VMCURRENTOPCODE = 64 THEN
      (* OP_MUL (B): R[a] = R[a] * R[a+1] (文字列なら繰り返し) *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 5 THEN
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 5 THEN
          VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM * VMSLOTF[VMREGSLOT + VMOPERANDA + 1].SLNUM;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
        ELSE
          VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM * DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM);
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
        END_IF;
      ELSE
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 5 THEN
          VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM) * VMSLOTF[VMREGSLOT + VMOPERANDA + 1].SLNUM;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
        ELSE
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 7 THEN
            IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG <> 4 THEN
              (* 繰り返す回数は整数だけ *)
              VMSTATUS := 3;
              VMERROR := 4;
              EXIT;
            END_IF;
            IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM < 0 THEN
              (* 負の回数。Ruby は ArgumentError *)
              VMSTATUS := 3;
              VMERROR := 4;
              EXIT;
            END_IF;
            IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM > 96 THEN
              (* 1 スロットに収まらない回数 *)
              VMSTATUS := 3;
              VMERROR := 10;
              EXIT;
            END_IF;
            (* プールの空きスロットを決める *)
            IF VMARRAYSP >= 32 THEN
              (* 順に渡すぶんは尽きた。前の走査が残した空き表から配る *)
              (* 空き表から配る。32 なら尽きた印 *)
              VMW3677 := 32;
              (* アドレスを載せる Z を 1 本借りる *)
              VMW3681 := Z6;
              (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
              IF VMW3687 < 32 THEN
                FOR VMW3676 := VMW3687 TO 31 DO
                  (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                  Z6 := VMW3676 * 52 + 6012;
                  (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                  IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                    VMW3677 := VMW3676;
                  END_IF;
                END_FOR;
              END_IF;
              (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
              VMW3687 := VMW3677 + 1;
              (* 借りた Z を返す *)
              Z6 := VMW3681;
              IF VMW3677 >= 32 THEN
                (* 空き表も尽きた。**ここで初めて走査する** *)
                (* --- 回収 (使い切ったときだけ走る) --- *)
                (* アドレスを載せる Z を 2 本借りる。確保の場所ごとに空きが違う *)
                VMW3681 := Z6;
                VMW3682 := Z7;
                (* 印と走査済みを消す *)
                FOR VMW3676 := 0 TO 31 DO
                  Z6 := VMW3676 * 52 + 6012;
                  D1Z6 := 0;
                  D2Z6 := 0;
                END_FOR;
                (* ルート。レジスタ全 80 個と汎用グローバル 300 個 *)
                (* **窓ではなく物理的な全レジスタ。** 外側のフレームの値も生きている *)
                FOR VMW3676 := 0 TO 379 DO
                  IF VMW3676 < 80 THEN
                    Z7 := VMW3676 * 4 + 4076;
                  ELSE
                    Z7 := (VMW3676 - 80) * 4 + 4812;
                  END_IF;
                  VMW3678 := D0Z7;
                  IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                    IF VMW3678 = 9 THEN
                      (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                      (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                      Z6 := (D1Z7) * 52 + 6012;
                      IF D1Z6 = 0 THEN
                        D1Z6 := 8;
                        VMW3680 := 1;
                      END_IF;
                      Z6 := (D2Z7) * 52 + 6012;
                      IF D1Z6 = 0 THEN
                        D1Z6 := 8;
                        VMW3680 := 1;
                      END_IF;
                    ELSIF VMW3678 = 10 THEN
                      (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                      IF D1Z7 > 0 THEN
                        Z6 := (D1Z7 - 1) * 52 + 6012;
                        IF D1Z6 = 0 THEN
                          D1Z6 := 10;
                          VMW3680 := 1;
                        END_IF;
                      END_IF;
                    ELSE
                      (* 文字列と配列。値がそのままスロット番号 *)
                      Z6 := (D1Z7) * 52 + 6012;
                      IF D1Z6 = 0 THEN
                        D1Z6 := VMW3678;
                        VMW3680 := 1;
                      END_IF;
                    END_IF;
                  END_IF;
                END_FOR;
                (* 確保してレジスタへ書くまでのスロット。**まだどこからも届かない** *)
                (* 1 つの命令で 2 つ取るところ (ハッシュ) で要る。0 なら無し *)
                IF VMW3679 > 0 THEN
                  Z6 := (VMW3679 - 1) * 52 + 6012;
                  IF D1Z6 = 0 THEN
                    D1Z6 := 8;
                    VMW3680 := 1;
                  END_IF;
                END_IF;
                (* 到達性を伝播する。印の付いたスロットの中身も辿る *)
                (* **印が増えなくなったら空回りします。** 最悪 32 周 *)
                (* **BREAK は使いません。** 命令ループの BREAK と違って内側の FOR を *)
                (* 抜けるだけですが、エラーの BREAK と見分けが付かなくなります *)
                (* ルート走査で印が付いているので 1 周は回す *)
                VMW3680 := 1;
                FOR VMW3683 := 0 TO 31 DO
                  IF VMW3680 <> 0 THEN
                    VMW3680 := 0;
                    FOR VMW3676 := 0 TO 31 DO
                      Z6 := VMW3676 * 52 + 6012;
                      (* 見出しのアドレスを覚える。印を付けるときに Z6 が壊れる *)
                      VMW3684 := Z6;
                      VMW3678 := D1Z6;
                      IF VMW3678 <> 0 THEN
                        IF D2Z6 = 0 THEN
                          D2Z6 := 1;
                          (* 文字列の中身はバイト列。辿らない *)
                          IF VMW3678 <> 7 THEN
                            IF VMW3678 = 10 THEN
                              (* インスタンス変数は容量いっぱい使う *)
                              VMW3686 := 12;
                            ELSE
                              (* 配列は要素数まで *)
                              VMW3686 := D0Z6;
                            END_IF;
                            (* **要素数 0 では 1 つも見ない。** 書いていない要素を値スロットと *)
                            (* して読むと、前に入っていた文字列のバイト列が型タグに見え、 *)
                            (* プールの外へ印を書きに行くことがある *)
                            (* 符号なしなので 0 - 1 が 65535 になるのも同じ理由で避ける *)
                            IF VMW3686 > 0 THEN
                              VMW3686 := VMW3686 - 1;
                              (* 要素は値スロットの並び。ルートと同じ手で印を付ける *)
                              FOR VMW3685 := 0 TO VMW3686 DO
                                Z7 := VMW3684 + 4 + VMW3685 * 4;
                                VMW3678 := D0Z7;
                                IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                                  IF VMW3678 = 9 THEN
                                    (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                                    (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                                    Z6 := (D1Z7) * 52 + 6012;
                                    IF D1Z6 = 0 THEN
                                      D1Z6 := 8;
                                      VMW3680 := 1;
                                    END_IF;
                                    Z6 := (D2Z7) * 52 + 6012;
                                    IF D1Z6 = 0 THEN
                                      D1Z6 := 8;
                                      VMW3680 := 1;
                                    END_IF;
                                  ELSIF VMW3678 = 10 THEN
                                    (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                                    IF D1Z7 > 0 THEN
                                      Z6 := (D1Z7 - 1) * 52 + 6012;
                                      IF D1Z6 = 0 THEN
                                        D1Z6 := 10;
                                        VMW3680 := 1;
                                      END_IF;
                                    END_IF;
                                  ELSE
                                    (* 文字列と配列。値がそのままスロット番号 *)
                                    Z6 := (D1Z7) * 52 + 6012;
                                    IF D1Z6 = 0 THEN
                                      D1Z6 := VMW3678;
                                      VMW3680 := 1;
                                    END_IF;
                                  END_IF;
                                END_IF;
                              END_FOR;
                            END_IF;
                          END_IF;
                        END_IF;
                      END_IF;
                    END_FOR;
                  END_IF;
                END_FOR;
                (* **印はここから空き表になる。** しおりを先頭へ戻す *)
                VMW3687 := 0;
                (* 借りた Z を返す *)
                Z6 := VMW3681;
                Z7 := VMW3682;
                (* 空き表から配る。32 なら尽きた印 *)
                VMW3677 := 32;
                (* アドレスを載せる Z を 1 本借りる *)
                VMW3681 := Z6;
                (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
                IF VMW3687 < 32 THEN
                  FOR VMW3676 := VMW3687 TO 31 DO
                    (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
                    Z6 := VMW3676 * 52 + 6012;
                    (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
                    IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                      VMW3677 := VMW3676;
                    END_IF;
                  END_FOR;
                END_IF;
                (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
                VMW3687 := VMW3677 + 1;
                (* 借りた Z を返す *)
                Z6 := VMW3681;
                IF VMW3677 >= 32 THEN
                  (* 全スロットが生きている。回収しても足りない *)
                  VMSTATUS := 3;
                  VMERROR := 10;
                  EXIT;
                END_IF;
              END_IF;
            ELSE
              (* まだ順に渡せる *)
              VMW3677 := VMARRAYSP;
            END_IF;
            VMSTRCOUNT := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM));   (* 繰り返す回数 *)
            Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
            Z4 := Z4 * 52 + 6012;
            VMTEMP32BL := INT_TO_DINT(D0Z4);   (* 元のバイト数 *)
            (* 1 スロットに収まること *)
            Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL)) * VMSTRCOUNT;
            IF Z6 > 96 THEN
              VMSTATUS := 3;
              VMERROR := 10;
              EXIT;
            END_IF;
            Z3 := VMW3677 * 52 + 6012;
            D0Z3 := 0;
            VMTEMP32L := 0;   (* 新しいスロットは空から始める *)
            IF VMSTRCOUNT > 0 THEN
              (* 回数のぶん継ぎ足す。**元も先も Z4 / Z3 のまま変わりません** *)
              FOR VMSTRINDEX := 1 TO VMSTRCOUNT DO
                IF VMTEMP32BL > 0 THEN
                  Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
                  Z6 := Z6 - 1;
                  FOR Z5 := 0 TO Z6 DO
                    (* 継ぎ足す元のバイトを 1 つ取り出す *)
                    Z7 := Z5 / 2;
                    Z8 := Z7 + Z4 + 4;
                    Z8 := D0Z8;
                    Z7 := Z7 * 2;
                    IF Z5 = Z7 THEN
                      (* 偶数の位置は上位バイト *)
                      VMDISPATCH := Z8 / 256;
                      Z8 := Z8 - VMDISPATCH * 256;
                      IF Z8 < 0 THEN
                        VMDISPATCH := VMDISPATCH - 1;
                      END_IF;
                      IF VMDISPATCH < 0 THEN
                        VMDISPATCH := VMDISPATCH + 256;
                      END_IF;
                      Z8 := VMDISPATCH;
                    ELSE
                      (* 奇数の位置は下位バイト *)
                      Z7 := Z8 / 256;
                      Z8 := Z8 - Z7 * 256;
                      IF Z8 < 0 THEN
                        Z8 := Z8 + 256;
                      END_IF;
                    END_IF;
                    (* 書き先の位置 (継ぎ足す先の長さ + 何バイト目か) *)
                    VMSTRTEMP := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L)) + Z5;
                    Z7 := VMSTRTEMP;
                    Z7 := Z7 / 2;
                    Z7 := Z7 + Z3 + 4;
                    VMSTRLIMIT := VMSTRTEMP / 2;
                    VMSTRLIMIT := VMSTRLIMIT * 2;
                    IF VMSTRTEMP = VMSTRLIMIT THEN
                      (* 偶数。下位バイトは 0 にしておく (次のバイトか詰め物が入る) *)
                      D0Z7 := Z8 * 256;
                    ELSE
                      (* 奇数。上位バイトを残して下位に入れる *)
                      VMSTRLIMIT := D0Z7;
                      VMDISPATCH := VMSTRLIMIT / 256;
                      VMSTRLIMIT := VMSTRLIMIT - VMDISPATCH * 256;
                      IF VMSTRLIMIT < 0 THEN
                        VMDISPATCH := VMDISPATCH - 1;
                      END_IF;
                      IF VMDISPATCH < 0 THEN
                        VMDISPATCH := VMDISPATCH + 256;
                      END_IF;
                      VMSTRLIMIT := VMDISPATCH;
                      D0Z7 := VMSTRLIMIT * 256 + Z8;
                    END_IF;
                  END_FOR;
                END_IF;
                (* 長さを更新する *)
                VMTEMP32L := VMTEMP32L + VMTEMP32BL;
                D0Z3 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));
              END_FOR;
            END_IF;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(VMW3677);   (* スロット番号 *)
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 7;
            (* 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない *)
            IF VMW3677 = VMARRAYSP THEN
              VMARRAYSP := VMARRAYSP + 1;
            END_IF;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM * VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          END_IF;
        END_IF;
      END_IF;

    ELSIF VMCURRENTOPCODE = 65 THEN
      (* OP_DIV (B): R[a] = R[a] / R[a+1] *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 5 THEN
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 5 THEN
          IF VMSLOTF[VMREGSLOT + VMOPERANDA + 1].SLNUM <> 0.0 THEN
            VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM / VMSLOTF[VMREGSLOT + VMOPERANDA + 1].SLNUM;
          ELSE
            (* 0 除算。KV の / は CR2012 を出すため実行せず、 *)
            (* IEEE754 の無限大 / 非数のビット列を直接置く *)
            (* 代入先は被除数と同じレジスタなので、先に符号から上位ワードを決める。 *)
            (* 被除数を書き換えてから符号を見ると、低位ワードを消した時点で *)
            (* 整数の 1-65535 が 0 になり、+Infinity が NaN になる *)
            VMTEMP32 := 32704;   (* 既定は NaN (0.0 / 0.0) *)
            IF VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM > 0.0 THEN
              VMTEMP32 := 32640;   (* +Infinity *)
            END_IF;
            IF VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM < 0.0 THEN
              VMTEMP32 := -128;   (* -Infinity *)
            END_IF;
            VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0 := 0;
            VMSLOTW[VMREGSLOT + VMOPERANDA].SLW1 := VMTEMP32;
          END_IF;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
        ELSE
          IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM <> 0 THEN
            VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM / DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM);
          ELSE
            (* 0 除算。KV の / は CR2012 を出すため実行せず、 *)
            (* IEEE754 の無限大 / 非数のビット列を直接置く *)
            (* 代入先は被除数と同じレジスタなので、先に符号から上位ワードを決める。 *)
            (* 被除数を書き換えてから符号を見ると、低位ワードを消した時点で *)
            (* 整数の 1-65535 が 0 になり、+Infinity が NaN になる *)
            VMTEMP32 := 32704;   (* 既定は NaN (0.0 / 0.0) *)
            IF VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM > 0.0 THEN
              VMTEMP32 := 32640;   (* +Infinity *)
            END_IF;
            IF VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM < 0.0 THEN
              VMTEMP32 := -128;   (* -Infinity *)
            END_IF;
            VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0 := 0;
            VMSLOTW[VMREGSLOT + VMOPERANDA].SLW1 := VMTEMP32;
          END_IF;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
        END_IF;
      ELSE
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 5 THEN
          IF VMSLOTF[VMREGSLOT + VMOPERANDA + 1].SLNUM <> 0.0 THEN
            VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM := DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM) / VMSLOTF[VMREGSLOT + VMOPERANDA + 1].SLNUM;
          ELSE
            (* 0 除算。KV の / は CR2012 を出すため実行せず、 *)
            (* IEEE754 の無限大 / 非数のビット列を直接置く *)
            (* 代入先は被除数と同じレジスタなので、先に符号から上位ワードを決める。 *)
            (* 被除数を書き換えてから符号を見ると、低位ワードを消した時点で *)
            (* 整数の 1-65535 が 0 になり、+Infinity が NaN になる *)
            VMTEMP32 := 32704;   (* 既定は NaN (0.0 / 0.0) *)
            IF VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM > 0 THEN
              VMTEMP32 := 32640;   (* +Infinity *)
            END_IF;
            IF VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM < 0 THEN
              VMTEMP32 := -128;   (* -Infinity *)
            END_IF;
            VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0 := 0;
            VMSLOTW[VMREGSLOT + VMOPERANDA].SLW1 := VMTEMP32;
          END_IF;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 5;
        ELSE
          IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM <> 0 THEN
            (* Ruby の整数除算は切り下げ。KV の / は0方向へ切り捨てるため補正する *)
            VMTEMP32L := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM;   (* 被除数を退避 *)
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM / VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM;
            VMTEMP32BL := VMTEMP32L - VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM * VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM;   (* 余り *)
            IF VMTEMP32BL <> 0 THEN
              (* 符号が異なるときだけ切り下げになる *)
              IF VMTEMP32L < 0 THEN
                IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM > 0 THEN
                  VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM - 1;
                END_IF;
              ELSE
                IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM < 0 THEN
                  VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM - 1;
                END_IF;
              END_IF;
            END_IF;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 4;
          ELSE
            VMSTATUS := 3;
            VMERROR := 1;
            EXIT;
          END_IF;
        END_IF;
      END_IF;

    ELSIF VMCURRENTOPCODE = 66 THEN
      (* OP_EQ (B): R[a] = (R[a] == R[a+1]) ? true : false *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      (* 数値は型が違っても値で比べる (Ruby では 1 == 1.0 は真) *)
      (* 数値以外は型と値の両方が一致したときだけ真 (nil == false は偽) *)
      (* 結果を R[a] に書くと比較元が壊れるため、先に判定してから代入する *)
      VMTEMP32 := 0;
      (* シンボルや配列のタグは 4 より大きいので、上限も見ないと *)
      (* 番号やスロット番号が数値として比べられてしまう *)
      Z3 := 0;
      IF (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG >= 4) AND (VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG <= 5) THEN
        Z3 := 1;
      END_IF;
      Z4 := 0;
      IF (VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG >= 4) AND (VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG <= 5) THEN
        Z4 := 1;
      END_IF;
      IF Z3 = 1 THEN
        IF Z4 = 1 THEN
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 5 THEN
            IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 5 THEN
              IF VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM = VMSLOTF[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
                VMTEMP32 := 1;
              END_IF;
            ELSE
              IF VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM = DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM) THEN
                VMTEMP32 := 1;
              END_IF;
            END_IF;
          ELSE
            IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 5 THEN
              IF DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM) = VMSLOTF[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
                VMTEMP32 := 1;
              END_IF;
            ELSE
              IF VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM = VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
                VMTEMP32 := 1;
              END_IF;
            END_IF;
          END_IF;
        ELSE
          (* 数値と非数値は等しくない *)
          VMDISPATCH := 0;
        END_IF;
      ELSE
        IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG THEN
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 7 THEN
            (* 文字列は中身で比べる。スロット番号ではない *)
            (* Z3 を借りる。返すまでの間に呼ぶ側の値を壊さないため *)
            VMSTRSAVEDZ := Z3;
            VMSTRFLAG := 0;
            Z3 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
            Z3 := Z3 * 52 + 6012;
            VMSTRTEMP := D0Z3;   (* バイト数 *)
            Z3 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM));
            Z3 := Z3 * 52 + 6012;
            IF VMSTRTEMP = D0Z3 THEN
              (* バイト数が同じ。ここから中身を見る *)
              VMSTRFLAG := 1;
              VMSTRLIMIT := VMSTRTEMP + 1;
              VMSTRLIMIT := VMSTRLIMIT / 2;   (* ワード数 *)
              IF VMSTRLIMIT > 0 THEN
                VMSTRLIMIT := VMSTRLIMIT - 1;
                FOR VMSTRINDEX := 0 TO VMSTRLIMIT DO
                  Z3 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
                  Z3 := Z3 * 52 + 6012;
                  Z3 := VMSTRINDEX + Z3 + 4;
                  VMSTRTEMP := D0Z3;
                  Z3 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM));
                  Z3 := Z3 * 52 + 6012;
                  Z3 := VMSTRINDEX + Z3 + 4;
                  IF VMSTRTEMP <> D0Z3 THEN
                    VMSTRFLAG := 0;
                  END_IF;
                END_FOR;
              END_IF;
            END_IF;
            (* 借りた Z3 を返す *)
            Z3 := VMSTRSAVEDZ;
            IF VMSTRFLAG = 1 THEN
              VMTEMP32 := 1;
            END_IF;
          ELSE
            IF VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM = VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
              VMTEMP32 := 1;
            END_IF;
          END_IF;
        END_IF;
      END_IF;
      IF VMTEMP32 = 1 THEN
        VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
        VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
      ELSE
        VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
        VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
      END_IF;

    ELSIF VMCURRENTOPCODE = 67 THEN
      (* OP_LT (B): R[a] = (R[a] < R[a+1]) ? true : false *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 5 THEN
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 5 THEN
          IF VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM < VMSLOTF[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
          END_IF;
        ELSE
          IF VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM < DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM) THEN
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
          END_IF;
        END_IF;
      ELSE
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 5 THEN
          IF DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM) < VMSLOTF[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
          END_IF;
        ELSE
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM < VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
          END_IF;
        END_IF;
      END_IF;

    ELSIF VMCURRENTOPCODE = 68 THEN
      (* OP_LE (B): R[a] = (R[a] <= R[a+1]) ? true : false *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 5 THEN
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 5 THEN
          IF VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM <= VMSLOTF[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
          END_IF;
        ELSE
          IF VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM <= DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM) THEN
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
          END_IF;
        END_IF;
      ELSE
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 5 THEN
          IF DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM) <= VMSLOTF[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
          END_IF;
        ELSE
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM <= VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
          END_IF;
        END_IF;
      END_IF;

    ELSIF VMCURRENTOPCODE = 69 THEN
      (* OP_GT (B): R[a] = (R[a] > R[a+1]) ? true : false *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 5 THEN
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 5 THEN
          IF VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM > VMSLOTF[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
          END_IF;
        ELSE
          IF VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM > DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM) THEN
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
          END_IF;
        END_IF;
      ELSE
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 5 THEN
          IF DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM) > VMSLOTF[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
          END_IF;
        ELSE
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM > VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
          END_IF;
        END_IF;
      END_IF;

    ELSE
      (* 未知のオペコード: エラー *)
      VMSTATUS := 3;
      VMERROR := VMCURRENTOPCODE;
      EXIT;

    END_IF;
  ELSIF VMCURRENTOPCODE <= 92 THEN
    (* オペコード 0x46 - 0x5C *)
    IF VMCURRENTOPCODE = 70 THEN
      (* OP_GE (B): R[a] = (R[a] >= R[a+1]) ? true : false *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 5 THEN
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 5 THEN
          IF VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM >= VMSLOTF[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
          END_IF;
        ELSE
          IF VMSLOTF[VMREGSLOT + VMOPERANDA].SLNUM >= DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM) THEN
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
          END_IF;
        END_IF;
      ELSE
        IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG = 5 THEN
          IF DINT_TO_REAL(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM) >= VMSLOTF[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
          END_IF;
        ELSE
          IF VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM >= VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM THEN
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 1;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 3;
          ELSE
            VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
            VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 2;
          END_IF;
        END_IF;
      END_IF;

    ELSIF VMCURRENTOPCODE = 71 THEN
      (* OP_ARRAY (BB): R[a] = [R[a] .. R[a+b-1]] *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMEXT2 := 0;
      (* プールの空きスロットを決める *)
      IF VMARRAYSP >= 32 THEN
        (* 順に渡すぶんは尽きた。前の走査が残した空き表から配る *)
        (* 空き表から配る。32 なら尽きた印 *)
        VMW3677 := 32;
        (* アドレスを載せる Z を 1 本借りる *)
        VMW3681 := Z6;
        (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
        IF VMW3687 < 32 THEN
          FOR VMW3676 := VMW3687 TO 31 DO
            (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
            Z6 := VMW3676 * 52 + 6012;
            (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
            IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
              VMW3677 := VMW3676;
            END_IF;
          END_FOR;
        END_IF;
        (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
        VMW3687 := VMW3677 + 1;
        (* 借りた Z を返す *)
        Z6 := VMW3681;
        IF VMW3677 >= 32 THEN
          (* 空き表も尽きた。**ここで初めて走査する** *)
          (* --- 回収 (使い切ったときだけ走る) --- *)
          (* アドレスを載せる Z を 2 本借りる。確保の場所ごとに空きが違う *)
          VMW3681 := Z6;
          VMW3682 := Z7;
          (* 印と走査済みを消す *)
          FOR VMW3676 := 0 TO 31 DO
            Z6 := VMW3676 * 52 + 6012;
            D1Z6 := 0;
            D2Z6 := 0;
          END_FOR;
          (* ルート。レジスタ全 80 個と汎用グローバル 300 個 *)
          (* **窓ではなく物理的な全レジスタ。** 外側のフレームの値も生きている *)
          FOR VMW3676 := 0 TO 379 DO
            IF VMW3676 < 80 THEN
              Z7 := VMW3676 * 4 + 4076;
            ELSE
              Z7 := (VMW3676 - 80) * 4 + 4812;
            END_IF;
            VMW3678 := D0Z7;
            IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
              IF VMW3678 = 9 THEN
                (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                Z6 := (D1Z7) * 52 + 6012;
                IF D1Z6 = 0 THEN
                  D1Z6 := 8;
                  VMW3680 := 1;
                END_IF;
                Z6 := (D2Z7) * 52 + 6012;
                IF D1Z6 = 0 THEN
                  D1Z6 := 8;
                  VMW3680 := 1;
                END_IF;
              ELSIF VMW3678 = 10 THEN
                (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                IF D1Z7 > 0 THEN
                  Z6 := (D1Z7 - 1) * 52 + 6012;
                  IF D1Z6 = 0 THEN
                    D1Z6 := 10;
                    VMW3680 := 1;
                  END_IF;
                END_IF;
              ELSE
                (* 文字列と配列。値がそのままスロット番号 *)
                Z6 := (D1Z7) * 52 + 6012;
                IF D1Z6 = 0 THEN
                  D1Z6 := VMW3678;
                  VMW3680 := 1;
                END_IF;
              END_IF;
            END_IF;
          END_FOR;
          (* 確保してレジスタへ書くまでのスロット。**まだどこからも届かない** *)
          (* 1 つの命令で 2 つ取るところ (ハッシュ) で要る。0 なら無し *)
          IF VMW3679 > 0 THEN
            Z6 := (VMW3679 - 1) * 52 + 6012;
            IF D1Z6 = 0 THEN
              D1Z6 := 8;
              VMW3680 := 1;
            END_IF;
          END_IF;
          (* 到達性を伝播する。印の付いたスロットの中身も辿る *)
          (* **印が増えなくなったら空回りします。** 最悪 32 周 *)
          (* **BREAK は使いません。** 命令ループの BREAK と違って内側の FOR を *)
          (* 抜けるだけですが、エラーの BREAK と見分けが付かなくなります *)
          (* ルート走査で印が付いているので 1 周は回す *)
          VMW3680 := 1;
          FOR VMW3683 := 0 TO 31 DO
            IF VMW3680 <> 0 THEN
              VMW3680 := 0;
              FOR VMW3676 := 0 TO 31 DO
                Z6 := VMW3676 * 52 + 6012;
                (* 見出しのアドレスを覚える。印を付けるときに Z6 が壊れる *)
                VMW3684 := Z6;
                VMW3678 := D1Z6;
                IF VMW3678 <> 0 THEN
                  IF D2Z6 = 0 THEN
                    D2Z6 := 1;
                    (* 文字列の中身はバイト列。辿らない *)
                    IF VMW3678 <> 7 THEN
                      IF VMW3678 = 10 THEN
                        (* インスタンス変数は容量いっぱい使う *)
                        VMW3686 := 12;
                      ELSE
                        (* 配列は要素数まで *)
                        VMW3686 := D0Z6;
                      END_IF;
                      (* **要素数 0 では 1 つも見ない。** 書いていない要素を値スロットと *)
                      (* して読むと、前に入っていた文字列のバイト列が型タグに見え、 *)
                      (* プールの外へ印を書きに行くことがある *)
                      (* 符号なしなので 0 - 1 が 65535 になるのも同じ理由で避ける *)
                      IF VMW3686 > 0 THEN
                        VMW3686 := VMW3686 - 1;
                        (* 要素は値スロットの並び。ルートと同じ手で印を付ける *)
                        FOR VMW3685 := 0 TO VMW3686 DO
                          Z7 := VMW3684 + 4 + VMW3685 * 4;
                          VMW3678 := D0Z7;
                          IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                            IF VMW3678 = 9 THEN
                              (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                              (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                              Z6 := (D1Z7) * 52 + 6012;
                              IF D1Z6 = 0 THEN
                                D1Z6 := 8;
                                VMW3680 := 1;
                              END_IF;
                              Z6 := (D2Z7) * 52 + 6012;
                              IF D1Z6 = 0 THEN
                                D1Z6 := 8;
                                VMW3680 := 1;
                              END_IF;
                            ELSIF VMW3678 = 10 THEN
                              (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                              IF D1Z7 > 0 THEN
                                Z6 := (D1Z7 - 1) * 52 + 6012;
                                IF D1Z6 = 0 THEN
                                  D1Z6 := 10;
                                  VMW3680 := 1;
                                END_IF;
                              END_IF;
                            ELSE
                              (* 文字列と配列。値がそのままスロット番号 *)
                              Z6 := (D1Z7) * 52 + 6012;
                              IF D1Z6 = 0 THEN
                                D1Z6 := VMW3678;
                                VMW3680 := 1;
                              END_IF;
                            END_IF;
                          END_IF;
                        END_FOR;
                      END_IF;
                    END_IF;
                  END_IF;
                END_IF;
              END_FOR;
            END_IF;
          END_FOR;
          (* **印はここから空き表になる。** しおりを先頭へ戻す *)
          VMW3687 := 0;
          (* 借りた Z を返す *)
          Z6 := VMW3681;
          Z7 := VMW3682;
          (* 空き表から配る。32 なら尽きた印 *)
          VMW3677 := 32;
          (* アドレスを載せる Z を 1 本借りる *)
          VMW3681 := Z6;
          (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
          IF VMW3687 < 32 THEN
            FOR VMW3676 := VMW3687 TO 31 DO
              (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
              Z6 := VMW3676 * 52 + 6012;
              (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
              IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                VMW3677 := VMW3676;
              END_IF;
            END_FOR;
          END_IF;
          (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
          VMW3687 := VMW3677 + 1;
          (* 借りた Z を返す *)
          Z6 := VMW3681;
          IF VMW3677 >= 32 THEN
            (* 全スロットが生きている。回収しても足りない *)
            VMSTATUS := 3;
            VMERROR := 10;
            EXIT;
          END_IF;
        END_IF;
      ELSE
        (* まだ順に渡せる *)
        VMW3677 := VMARRAYSP;
      END_IF;
      IF VMOPERANDB > 12 THEN
        (* 1 スロットの容量を超える要素数 *)
        VMSTATUS := 3;
        VMERROR := 10;
        EXIT;
      END_IF;
      (* スロットの見出し *)
      Z2 := VMW3677 * 52 + 6012;
      D0Z2 := VMOPERANDB;
      (* 要素を写す。要素数 0 (空配列) では引き算もしない *)
      (* EM は16ビット符号なしのため、0 - 1 は 65535 になり得る *)
      IF VMOPERANDB > 0 THEN
        Z3 := VMOPERANDB - 1;
        FOR Z4 := 0 TO Z3 DO
          Z5 := (VMOPERANDA + Z4) * 4 + VMREGBASE + 4000;
          Z6 := Z4 * 4 + Z2 + 4;
          VMSLOT[(Z6 - 4000) / 4].SLNUM := VMSLOT[(Z5 - 4000) / 4].SLNUM;
          VMSLOT[(Z6 - 4000) / 4].SLTAG := VMSLOT[(Z5 - 4000) / 4].SLTAG;
        END_FOR;
      END_IF;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(VMW3677);   (* スロット番号 *)
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 8;
      (* 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない *)
      IF VMW3677 = VMARRAYSP THEN
        VMARRAYSP := VMARRAYSP + 1;
      END_IF;

    ELSIF VMCURRENTOPCODE = 72 THEN
      (* OP_ARRAY2 (BBB): R[a] = [R[b] .. R[b+c-1]] *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMOPERANDC := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      (* プールの空きスロットを決める *)
      IF VMARRAYSP >= 32 THEN
        (* 順に渡すぶんは尽きた。前の走査が残した空き表から配る *)
        (* 空き表から配る。32 なら尽きた印 *)
        VMW3677 := 32;
        (* アドレスを載せる Z を 1 本借りる *)
        VMW3681 := Z6;
        (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
        IF VMW3687 < 32 THEN
          FOR VMW3676 := VMW3687 TO 31 DO
            (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
            Z6 := VMW3676 * 52 + 6012;
            (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
            IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
              VMW3677 := VMW3676;
            END_IF;
          END_FOR;
        END_IF;
        (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
        VMW3687 := VMW3677 + 1;
        (* 借りた Z を返す *)
        Z6 := VMW3681;
        IF VMW3677 >= 32 THEN
          (* 空き表も尽きた。**ここで初めて走査する** *)
          (* --- 回収 (使い切ったときだけ走る) --- *)
          (* アドレスを載せる Z を 2 本借りる。確保の場所ごとに空きが違う *)
          VMW3681 := Z6;
          VMW3682 := Z7;
          (* 印と走査済みを消す *)
          FOR VMW3676 := 0 TO 31 DO
            Z6 := VMW3676 * 52 + 6012;
            D1Z6 := 0;
            D2Z6 := 0;
          END_FOR;
          (* ルート。レジスタ全 80 個と汎用グローバル 300 個 *)
          (* **窓ではなく物理的な全レジスタ。** 外側のフレームの値も生きている *)
          FOR VMW3676 := 0 TO 379 DO
            IF VMW3676 < 80 THEN
              Z7 := VMW3676 * 4 + 4076;
            ELSE
              Z7 := (VMW3676 - 80) * 4 + 4812;
            END_IF;
            VMW3678 := D0Z7;
            IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
              IF VMW3678 = 9 THEN
                (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                Z6 := (D1Z7) * 52 + 6012;
                IF D1Z6 = 0 THEN
                  D1Z6 := 8;
                  VMW3680 := 1;
                END_IF;
                Z6 := (D2Z7) * 52 + 6012;
                IF D1Z6 = 0 THEN
                  D1Z6 := 8;
                  VMW3680 := 1;
                END_IF;
              ELSIF VMW3678 = 10 THEN
                (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                IF D1Z7 > 0 THEN
                  Z6 := (D1Z7 - 1) * 52 + 6012;
                  IF D1Z6 = 0 THEN
                    D1Z6 := 10;
                    VMW3680 := 1;
                  END_IF;
                END_IF;
              ELSE
                (* 文字列と配列。値がそのままスロット番号 *)
                Z6 := (D1Z7) * 52 + 6012;
                IF D1Z6 = 0 THEN
                  D1Z6 := VMW3678;
                  VMW3680 := 1;
                END_IF;
              END_IF;
            END_IF;
          END_FOR;
          (* 確保してレジスタへ書くまでのスロット。**まだどこからも届かない** *)
          (* 1 つの命令で 2 つ取るところ (ハッシュ) で要る。0 なら無し *)
          IF VMW3679 > 0 THEN
            Z6 := (VMW3679 - 1) * 52 + 6012;
            IF D1Z6 = 0 THEN
              D1Z6 := 8;
              VMW3680 := 1;
            END_IF;
          END_IF;
          (* 到達性を伝播する。印の付いたスロットの中身も辿る *)
          (* **印が増えなくなったら空回りします。** 最悪 32 周 *)
          (* **BREAK は使いません。** 命令ループの BREAK と違って内側の FOR を *)
          (* 抜けるだけですが、エラーの BREAK と見分けが付かなくなります *)
          (* ルート走査で印が付いているので 1 周は回す *)
          VMW3680 := 1;
          FOR VMW3683 := 0 TO 31 DO
            IF VMW3680 <> 0 THEN
              VMW3680 := 0;
              FOR VMW3676 := 0 TO 31 DO
                Z6 := VMW3676 * 52 + 6012;
                (* 見出しのアドレスを覚える。印を付けるときに Z6 が壊れる *)
                VMW3684 := Z6;
                VMW3678 := D1Z6;
                IF VMW3678 <> 0 THEN
                  IF D2Z6 = 0 THEN
                    D2Z6 := 1;
                    (* 文字列の中身はバイト列。辿らない *)
                    IF VMW3678 <> 7 THEN
                      IF VMW3678 = 10 THEN
                        (* インスタンス変数は容量いっぱい使う *)
                        VMW3686 := 12;
                      ELSE
                        (* 配列は要素数まで *)
                        VMW3686 := D0Z6;
                      END_IF;
                      (* **要素数 0 では 1 つも見ない。** 書いていない要素を値スロットと *)
                      (* して読むと、前に入っていた文字列のバイト列が型タグに見え、 *)
                      (* プールの外へ印を書きに行くことがある *)
                      (* 符号なしなので 0 - 1 が 65535 になるのも同じ理由で避ける *)
                      IF VMW3686 > 0 THEN
                        VMW3686 := VMW3686 - 1;
                        (* 要素は値スロットの並び。ルートと同じ手で印を付ける *)
                        FOR VMW3685 := 0 TO VMW3686 DO
                          Z7 := VMW3684 + 4 + VMW3685 * 4;
                          VMW3678 := D0Z7;
                          IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                            IF VMW3678 = 9 THEN
                              (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                              (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                              Z6 := (D1Z7) * 52 + 6012;
                              IF D1Z6 = 0 THEN
                                D1Z6 := 8;
                                VMW3680 := 1;
                              END_IF;
                              Z6 := (D2Z7) * 52 + 6012;
                              IF D1Z6 = 0 THEN
                                D1Z6 := 8;
                                VMW3680 := 1;
                              END_IF;
                            ELSIF VMW3678 = 10 THEN
                              (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                              IF D1Z7 > 0 THEN
                                Z6 := (D1Z7 - 1) * 52 + 6012;
                                IF D1Z6 = 0 THEN
                                  D1Z6 := 10;
                                  VMW3680 := 1;
                                END_IF;
                              END_IF;
                            ELSE
                              (* 文字列と配列。値がそのままスロット番号 *)
                              Z6 := (D1Z7) * 52 + 6012;
                              IF D1Z6 = 0 THEN
                                D1Z6 := VMW3678;
                                VMW3680 := 1;
                              END_IF;
                            END_IF;
                          END_IF;
                        END_FOR;
                      END_IF;
                    END_IF;
                  END_IF;
                END_IF;
              END_FOR;
            END_IF;
          END_FOR;
          (* **印はここから空き表になる。** しおりを先頭へ戻す *)
          VMW3687 := 0;
          (* 借りた Z を返す *)
          Z6 := VMW3681;
          Z7 := VMW3682;
          (* 空き表から配る。32 なら尽きた印 *)
          VMW3677 := 32;
          (* アドレスを載せる Z を 1 本借りる *)
          VMW3681 := Z6;
          (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
          IF VMW3687 < 32 THEN
            FOR VMW3676 := VMW3687 TO 31 DO
              (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
              Z6 := VMW3676 * 52 + 6012;
              (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
              IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                VMW3677 := VMW3676;
              END_IF;
            END_FOR;
          END_IF;
          (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
          VMW3687 := VMW3677 + 1;
          (* 借りた Z を返す *)
          Z6 := VMW3681;
          IF VMW3677 >= 32 THEN
            (* 全スロットが生きている。回収しても足りない *)
            VMSTATUS := 3;
            VMERROR := 10;
            EXIT;
          END_IF;
        END_IF;
      ELSE
        (* まだ順に渡せる *)
        VMW3677 := VMARRAYSP;
      END_IF;
      IF VMOPERANDC > 12 THEN
        (* 1 スロットの容量を超える要素数 *)
        VMSTATUS := 3;
        VMERROR := 10;
        EXIT;
      END_IF;
      (* スロットの見出し *)
      Z2 := VMW3677 * 52 + 6012;
      D0Z2 := VMOPERANDC;
      (* 要素を写す。要素数 0 (空配列) では引き算もしない *)
      (* EM は16ビット符号なしのため、0 - 1 は 65535 になり得る *)
      IF VMOPERANDC > 0 THEN
        Z3 := VMOPERANDC - 1;
        FOR Z4 := 0 TO Z3 DO
          Z5 := (VMOPERANDB + Z4) * 4 + VMREGBASE + 4000;
          Z6 := Z4 * 4 + Z2 + 4;
          VMSLOT[(Z6 - 4000) / 4].SLNUM := VMSLOT[(Z5 - 4000) / 4].SLNUM;
          VMSLOT[(Z6 - 4000) / 4].SLTAG := VMSLOT[(Z5 - 4000) / 4].SLTAG;
        END_FOR;
      END_IF;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(VMW3677);   (* スロット番号 *)
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 8;
      (* 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない *)
      IF VMW3677 = VMARRAYSP THEN
        VMARRAYSP := VMARRAYSP + 1;
      END_IF;

    ELSIF VMCURRENTOPCODE = 81 THEN
      (* OP_STRING (BB): R[a] = pool[b] の複製 (文字列) *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMEXT2 := 0;
      (* 文字列は値スロットに入らない。位置とバイト数だけが入っている *)
      Z3 := VMFSLOTW[(VMCURPOOL) / 4 + VMOPERANDB].SLW0;   (* 文字列領域の位置 (ワード) *)
      Z4 := VMFSLOTW[(VMCURPOOL) / 4 + VMOPERANDB].SLW1;   (* バイト数 *)
      (* プールの空きスロットを決める *)
      IF VMARRAYSP >= 32 THEN
        (* 順に渡すぶんは尽きた。前の走査が残した空き表から配る *)
        (* 空き表から配る。32 なら尽きた印 *)
        VMW3677 := 32;
        (* アドレスを載せる Z を 1 本借りる *)
        VMW3681 := Z6;
        (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
        IF VMW3687 < 32 THEN
          FOR VMW3676 := VMW3687 TO 31 DO
            (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
            Z6 := VMW3676 * 52 + 6012;
            (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
            IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
              VMW3677 := VMW3676;
            END_IF;
          END_FOR;
        END_IF;
        (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
        VMW3687 := VMW3677 + 1;
        (* 借りた Z を返す *)
        Z6 := VMW3681;
        IF VMW3677 >= 32 THEN
          (* 空き表も尽きた。**ここで初めて走査する** *)
          (* --- 回収 (使い切ったときだけ走る) --- *)
          (* アドレスを載せる Z を 2 本借りる。確保の場所ごとに空きが違う *)
          VMW3681 := Z6;
          VMW3682 := Z7;
          (* 印と走査済みを消す *)
          FOR VMW3676 := 0 TO 31 DO
            Z6 := VMW3676 * 52 + 6012;
            D1Z6 := 0;
            D2Z6 := 0;
          END_FOR;
          (* ルート。レジスタ全 80 個と汎用グローバル 300 個 *)
          (* **窓ではなく物理的な全レジスタ。** 外側のフレームの値も生きている *)
          FOR VMW3676 := 0 TO 379 DO
            IF VMW3676 < 80 THEN
              Z7 := VMW3676 * 4 + 4076;
            ELSE
              Z7 := (VMW3676 - 80) * 4 + 4812;
            END_IF;
            VMW3678 := D0Z7;
            IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
              IF VMW3678 = 9 THEN
                (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                Z6 := (D1Z7) * 52 + 6012;
                IF D1Z6 = 0 THEN
                  D1Z6 := 8;
                  VMW3680 := 1;
                END_IF;
                Z6 := (D2Z7) * 52 + 6012;
                IF D1Z6 = 0 THEN
                  D1Z6 := 8;
                  VMW3680 := 1;
                END_IF;
              ELSIF VMW3678 = 10 THEN
                (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                IF D1Z7 > 0 THEN
                  Z6 := (D1Z7 - 1) * 52 + 6012;
                  IF D1Z6 = 0 THEN
                    D1Z6 := 10;
                    VMW3680 := 1;
                  END_IF;
                END_IF;
              ELSE
                (* 文字列と配列。値がそのままスロット番号 *)
                Z6 := (D1Z7) * 52 + 6012;
                IF D1Z6 = 0 THEN
                  D1Z6 := VMW3678;
                  VMW3680 := 1;
                END_IF;
              END_IF;
            END_IF;
          END_FOR;
          (* 確保してレジスタへ書くまでのスロット。**まだどこからも届かない** *)
          (* 1 つの命令で 2 つ取るところ (ハッシュ) で要る。0 なら無し *)
          IF VMW3679 > 0 THEN
            Z6 := (VMW3679 - 1) * 52 + 6012;
            IF D1Z6 = 0 THEN
              D1Z6 := 8;
              VMW3680 := 1;
            END_IF;
          END_IF;
          (* 到達性を伝播する。印の付いたスロットの中身も辿る *)
          (* **印が増えなくなったら空回りします。** 最悪 32 周 *)
          (* **BREAK は使いません。** 命令ループの BREAK と違って内側の FOR を *)
          (* 抜けるだけですが、エラーの BREAK と見分けが付かなくなります *)
          (* ルート走査で印が付いているので 1 周は回す *)
          VMW3680 := 1;
          FOR VMW3683 := 0 TO 31 DO
            IF VMW3680 <> 0 THEN
              VMW3680 := 0;
              FOR VMW3676 := 0 TO 31 DO
                Z6 := VMW3676 * 52 + 6012;
                (* 見出しのアドレスを覚える。印を付けるときに Z6 が壊れる *)
                VMW3684 := Z6;
                VMW3678 := D1Z6;
                IF VMW3678 <> 0 THEN
                  IF D2Z6 = 0 THEN
                    D2Z6 := 1;
                    (* 文字列の中身はバイト列。辿らない *)
                    IF VMW3678 <> 7 THEN
                      IF VMW3678 = 10 THEN
                        (* インスタンス変数は容量いっぱい使う *)
                        VMW3686 := 12;
                      ELSE
                        (* 配列は要素数まで *)
                        VMW3686 := D0Z6;
                      END_IF;
                      (* **要素数 0 では 1 つも見ない。** 書いていない要素を値スロットと *)
                      (* して読むと、前に入っていた文字列のバイト列が型タグに見え、 *)
                      (* プールの外へ印を書きに行くことがある *)
                      (* 符号なしなので 0 - 1 が 65535 になるのも同じ理由で避ける *)
                      IF VMW3686 > 0 THEN
                        VMW3686 := VMW3686 - 1;
                        (* 要素は値スロットの並び。ルートと同じ手で印を付ける *)
                        FOR VMW3685 := 0 TO VMW3686 DO
                          Z7 := VMW3684 + 4 + VMW3685 * 4;
                          VMW3678 := D0Z7;
                          IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                            IF VMW3678 = 9 THEN
                              (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                              (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                              Z6 := (D1Z7) * 52 + 6012;
                              IF D1Z6 = 0 THEN
                                D1Z6 := 8;
                                VMW3680 := 1;
                              END_IF;
                              Z6 := (D2Z7) * 52 + 6012;
                              IF D1Z6 = 0 THEN
                                D1Z6 := 8;
                                VMW3680 := 1;
                              END_IF;
                            ELSIF VMW3678 = 10 THEN
                              (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                              IF D1Z7 > 0 THEN
                                Z6 := (D1Z7 - 1) * 52 + 6012;
                                IF D1Z6 = 0 THEN
                                  D1Z6 := 10;
                                  VMW3680 := 1;
                                END_IF;
                              END_IF;
                            ELSE
                              (* 文字列と配列。値がそのままスロット番号 *)
                              Z6 := (D1Z7) * 52 + 6012;
                              IF D1Z6 = 0 THEN
                                D1Z6 := VMW3678;
                                VMW3680 := 1;
                              END_IF;
                            END_IF;
                          END_IF;
                        END_FOR;
                      END_IF;
                    END_IF;
                  END_IF;
                END_IF;
              END_FOR;
            END_IF;
          END_FOR;
          (* **印はここから空き表になる。** しおりを先頭へ戻す *)
          VMW3687 := 0;
          (* 借りた Z を返す *)
          Z6 := VMW3681;
          Z7 := VMW3682;
          (* 空き表から配る。32 なら尽きた印 *)
          VMW3677 := 32;
          (* アドレスを載せる Z を 1 本借りる *)
          VMW3681 := Z6;
          (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
          IF VMW3687 < 32 THEN
            FOR VMW3676 := VMW3687 TO 31 DO
              (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
              Z6 := VMW3676 * 52 + 6012;
              (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
              IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                VMW3677 := VMW3676;
              END_IF;
            END_FOR;
          END_IF;
          (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
          VMW3687 := VMW3677 + 1;
          (* 借りた Z を返す *)
          Z6 := VMW3681;
          IF VMW3677 >= 32 THEN
            (* 全スロットが生きている。回収しても足りない *)
            VMSTATUS := 3;
            VMERROR := 10;
            EXIT;
          END_IF;
        END_IF;
      ELSE
        (* まだ順に渡せる *)
        VMW3677 := VMARRAYSP;
      END_IF;
      IF Z4 > 96 THEN
        (* 1 スロットに収まらない (ホストでも見ているが念のため) *)
        VMSTATUS := 3;
        VMERROR := 10;
        EXIT;
      END_IF;
      (* スロットの見出しはバイト数 *)
      Z5 := VMW3677 * 52 + 6012;
      D0Z5 := Z4;
      (* ワード単位で写す。並びが同じなので詰め替えは要らない *)
      (* 奇数バイトのときは最後のワードの下位バイトが 0 になる *)
      Z6 := (Z4 + 1) / 2;   (* ワード数 *)
      IF Z6 > 0 THEN
        Z6 := Z6 - 1;
        FOR Z7 := 0 TO Z6 DO
          Z8 := Z7 + Z3 + VMIREPTABLE + 28672;
          Z2 := Z7 + Z5 + 4;
          D0Z2 := ZR0Z8;
        END_FOR;
      END_IF;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(VMW3677);   (* スロット番号 *)
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 7;
      (* 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない *)
      IF VMW3677 = VMARRAYSP THEN
        VMARRAYSP := VMARRAYSP + 1;
      END_IF;

    ELSIF VMCURRENTOPCODE = 82 THEN
      (* OP_STRCAT (B): R[a] = R[a] + R[a+1] (文字列を継ぎ足す) *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG <> 7 THEN
        VMSTATUS := 3;
        VMERROR := 4;
        EXIT;
      END_IF;
      IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG <> 7 THEN
        VMSTATUS := 3;
        VMERROR := 4;
        EXIT;
      END_IF;
      Z3 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM));
      Z3 := Z3 * 52 + 6012;
      Z4 := WORD_TO_INT(DINT_TO_WORD(VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLNUM));
      Z4 := Z4 * 52 + 6012;
      VMTEMP32L := INT_TO_DINT(D0Z3);
      VMTEMP32BL := INT_TO_DINT(D0Z4);
      (* 1 スロットに収まること *)
      Z5 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L)) + WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
      IF Z5 > 96 THEN
        VMSTATUS := 3;
        VMERROR := 10;
        EXIT;
      END_IF;
      IF VMTEMP32BL > 0 THEN
        Z6 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32BL));
        Z6 := Z6 - 1;
        FOR Z5 := 0 TO Z6 DO
          (* 継ぎ足す元のバイトを 1 つ取り出す *)
          Z7 := Z5 / 2;
          Z8 := Z7 + Z4 + 4;
          Z8 := D0Z8;
          Z7 := Z7 * 2;
          IF Z5 = Z7 THEN
            (* 偶数の位置は上位バイト *)
            VMDISPATCH := Z8 / 256;
            Z8 := Z8 - VMDISPATCH * 256;
            IF Z8 < 0 THEN
              VMDISPATCH := VMDISPATCH - 1;
            END_IF;
            IF VMDISPATCH < 0 THEN
              VMDISPATCH := VMDISPATCH + 256;
            END_IF;
            Z8 := VMDISPATCH;
          ELSE
            (* 奇数の位置は下位バイト *)
            Z7 := Z8 / 256;
            Z8 := Z8 - Z7 * 256;
            IF Z8 < 0 THEN
              Z8 := Z8 + 256;
            END_IF;
          END_IF;
          (* 書き先の位置 (継ぎ足す先の長さ + 何バイト目か) *)
          VMSTRTEMP := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L)) + Z5;
          Z7 := VMSTRTEMP;
          Z7 := Z7 / 2;
          Z7 := Z7 + Z3 + 4;
          VMSTRLIMIT := VMSTRTEMP / 2;
          VMSTRLIMIT := VMSTRLIMIT * 2;
          IF VMSTRTEMP = VMSTRLIMIT THEN
            (* 偶数。下位バイトは 0 にしておく (次のバイトか詰め物が入る) *)
            D0Z7 := Z8 * 256;
          ELSE
            (* 奇数。上位バイトを残して下位に入れる *)
            VMSTRLIMIT := D0Z7;
            VMDISPATCH := VMSTRLIMIT / 256;
            VMSTRLIMIT := VMSTRLIMIT - VMDISPATCH * 256;
            IF VMSTRLIMIT < 0 THEN
              VMDISPATCH := VMDISPATCH - 1;
            END_IF;
            IF VMDISPATCH < 0 THEN
              VMDISPATCH := VMDISPATCH + 256;
            END_IF;
            VMSTRLIMIT := VMDISPATCH;
            D0Z7 := VMSTRLIMIT * 256 + Z8;
          END_IF;
        END_FOR;
      END_IF;
      (* 長さを更新する *)
      VMTEMP32L := VMTEMP32L + VMTEMP32BL;
      D0Z3 := WORD_TO_INT(DINT_TO_WORD(VMTEMP32L));

    ELSIF VMCURRENTOPCODE = 83 THEN
      (* OP_HASH (BB): R[a] = { R[a] => R[a+1], .. } (b 組) *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMEXT2 := 0;
      (* ハッシュは配列 2 本。**別々に取る。** 回収が返すスロットは連続しない *)
      (* プールの空きスロットを決める *)
      IF VMARRAYSP >= 32 THEN
        (* 順に渡すぶんは尽きた。前の走査が残した空き表から配る *)
        (* 空き表から配る。32 なら尽きた印 *)
        VMW3677 := 32;
        (* アドレスを載せる Z を 1 本借りる *)
        VMW3681 := Z6;
        (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
        IF VMW3687 < 32 THEN
          FOR VMW3676 := VMW3687 TO 31 DO
            (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
            Z6 := VMW3676 * 52 + 6012;
            (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
            IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
              VMW3677 := VMW3676;
            END_IF;
          END_FOR;
        END_IF;
        (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
        VMW3687 := VMW3677 + 1;
        (* 借りた Z を返す *)
        Z6 := VMW3681;
        IF VMW3677 >= 32 THEN
          (* 空き表も尽きた。**ここで初めて走査する** *)
          (* --- 回収 (使い切ったときだけ走る) --- *)
          (* アドレスを載せる Z を 2 本借りる。確保の場所ごとに空きが違う *)
          VMW3681 := Z6;
          VMW3682 := Z7;
          (* 印と走査済みを消す *)
          FOR VMW3676 := 0 TO 31 DO
            Z6 := VMW3676 * 52 + 6012;
            D1Z6 := 0;
            D2Z6 := 0;
          END_FOR;
          (* ルート。レジスタ全 80 個と汎用グローバル 300 個 *)
          (* **窓ではなく物理的な全レジスタ。** 外側のフレームの値も生きている *)
          FOR VMW3676 := 0 TO 379 DO
            IF VMW3676 < 80 THEN
              Z7 := VMW3676 * 4 + 4076;
            ELSE
              Z7 := (VMW3676 - 80) * 4 + 4812;
            END_IF;
            VMW3678 := D0Z7;
            IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
              IF VMW3678 = 9 THEN
                (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                Z6 := (D1Z7) * 52 + 6012;
                IF D1Z6 = 0 THEN
                  D1Z6 := 8;
                  VMW3680 := 1;
                END_IF;
                Z6 := (D2Z7) * 52 + 6012;
                IF D1Z6 = 0 THEN
                  D1Z6 := 8;
                  VMW3680 := 1;
                END_IF;
              ELSIF VMW3678 = 10 THEN
                (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                IF D1Z7 > 0 THEN
                  Z6 := (D1Z7 - 1) * 52 + 6012;
                  IF D1Z6 = 0 THEN
                    D1Z6 := 10;
                    VMW3680 := 1;
                  END_IF;
                END_IF;
              ELSE
                (* 文字列と配列。値がそのままスロット番号 *)
                Z6 := (D1Z7) * 52 + 6012;
                IF D1Z6 = 0 THEN
                  D1Z6 := VMW3678;
                  VMW3680 := 1;
                END_IF;
              END_IF;
            END_IF;
          END_FOR;
          (* 確保してレジスタへ書くまでのスロット。**まだどこからも届かない** *)
          (* 1 つの命令で 2 つ取るところ (ハッシュ) で要る。0 なら無し *)
          IF VMW3679 > 0 THEN
            Z6 := (VMW3679 - 1) * 52 + 6012;
            IF D1Z6 = 0 THEN
              D1Z6 := 8;
              VMW3680 := 1;
            END_IF;
          END_IF;
          (* 到達性を伝播する。印の付いたスロットの中身も辿る *)
          (* **印が増えなくなったら空回りします。** 最悪 32 周 *)
          (* **BREAK は使いません。** 命令ループの BREAK と違って内側の FOR を *)
          (* 抜けるだけですが、エラーの BREAK と見分けが付かなくなります *)
          (* ルート走査で印が付いているので 1 周は回す *)
          VMW3680 := 1;
          FOR VMW3683 := 0 TO 31 DO
            IF VMW3680 <> 0 THEN
              VMW3680 := 0;
              FOR VMW3676 := 0 TO 31 DO
                Z6 := VMW3676 * 52 + 6012;
                (* 見出しのアドレスを覚える。印を付けるときに Z6 が壊れる *)
                VMW3684 := Z6;
                VMW3678 := D1Z6;
                IF VMW3678 <> 0 THEN
                  IF D2Z6 = 0 THEN
                    D2Z6 := 1;
                    (* 文字列の中身はバイト列。辿らない *)
                    IF VMW3678 <> 7 THEN
                      IF VMW3678 = 10 THEN
                        (* インスタンス変数は容量いっぱい使う *)
                        VMW3686 := 12;
                      ELSE
                        (* 配列は要素数まで *)
                        VMW3686 := D0Z6;
                      END_IF;
                      (* **要素数 0 では 1 つも見ない。** 書いていない要素を値スロットと *)
                      (* して読むと、前に入っていた文字列のバイト列が型タグに見え、 *)
                      (* プールの外へ印を書きに行くことがある *)
                      (* 符号なしなので 0 - 1 が 65535 になるのも同じ理由で避ける *)
                      IF VMW3686 > 0 THEN
                        VMW3686 := VMW3686 - 1;
                        (* 要素は値スロットの並び。ルートと同じ手で印を付ける *)
                        FOR VMW3685 := 0 TO VMW3686 DO
                          Z7 := VMW3684 + 4 + VMW3685 * 4;
                          VMW3678 := D0Z7;
                          IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                            IF VMW3678 = 9 THEN
                              (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                              (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                              Z6 := (D1Z7) * 52 + 6012;
                              IF D1Z6 = 0 THEN
                                D1Z6 := 8;
                                VMW3680 := 1;
                              END_IF;
                              Z6 := (D2Z7) * 52 + 6012;
                              IF D1Z6 = 0 THEN
                                D1Z6 := 8;
                                VMW3680 := 1;
                              END_IF;
                            ELSIF VMW3678 = 10 THEN
                              (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                              IF D1Z7 > 0 THEN
                                Z6 := (D1Z7 - 1) * 52 + 6012;
                                IF D1Z6 = 0 THEN
                                  D1Z6 := 10;
                                  VMW3680 := 1;
                                END_IF;
                              END_IF;
                            ELSE
                              (* 文字列と配列。値がそのままスロット番号 *)
                              Z6 := (D1Z7) * 52 + 6012;
                              IF D1Z6 = 0 THEN
                                D1Z6 := VMW3678;
                                VMW3680 := 1;
                              END_IF;
                            END_IF;
                          END_IF;
                        END_FOR;
                      END_IF;
                    END_IF;
                  END_IF;
                END_IF;
              END_FOR;
            END_IF;
          END_FOR;
          (* **印はここから空き表になる。** しおりを先頭へ戻す *)
          VMW3687 := 0;
          (* 借りた Z を返す *)
          Z6 := VMW3681;
          Z7 := VMW3682;
          (* 空き表から配る。32 なら尽きた印 *)
          VMW3677 := 32;
          (* アドレスを載せる Z を 1 本借りる *)
          VMW3681 := Z6;
          (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
          IF VMW3687 < 32 THEN
            FOR VMW3676 := VMW3687 TO 31 DO
              (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
              Z6 := VMW3676 * 52 + 6012;
              (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
              IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                VMW3677 := VMW3676;
              END_IF;
            END_FOR;
          END_IF;
          (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
          VMW3687 := VMW3677 + 1;
          (* 借りた Z を返す *)
          Z6 := VMW3681;
          IF VMW3677 >= 32 THEN
            (* 全スロットが生きている。回収しても足りない *)
            VMSTATUS := 3;
            VMERROR := 10;
            EXIT;
          END_IF;
        END_IF;
      ELSE
        (* まだ順に渡せる *)
        VMW3677 := VMARRAYSP;
      END_IF;
      IF VMOPERANDB > 12 THEN
        (* 1 スロットの容量を超える組の数 *)
        VMSTATUS := 3;
        VMERROR := 10;
        EXIT;
      END_IF;
      (* 鍵の配列の見出し。**要素数は 0 にしておく。** *)
      (* まだ中身を写していないので、回収に要素を見せない *)
      Z2 := VMW3677 * 52 + 6012;
      D0Z2 := 0;
      (* **レジスタへ書くまで守る。** 2 本目の確保が回収を起こしたとき、 *)
      (* 1 本目はまだどのレジスタからも届かない *)
      VMW3679 := VMW3677 + 1;
      (* 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない *)
      IF VMW3677 = VMARRAYSP THEN
        VMARRAYSP := VMARRAYSP + 1;
      END_IF;
      (* 値の配列の見出し。ここでも回収が走り得る *)
      (* プールの空きスロットを決める *)
      IF VMARRAYSP >= 32 THEN
        (* 順に渡すぶんは尽きた。前の走査が残した空き表から配る *)
        (* 空き表から配る。32 なら尽きた印 *)
        VMW3677 := 32;
        (* アドレスを載せる Z を 1 本借りる *)
        VMW3681 := Z6;
        (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
        IF VMW3687 < 32 THEN
          FOR VMW3676 := VMW3687 TO 31 DO
            (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
            Z6 := VMW3676 * 52 + 6012;
            (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
            IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
              VMW3677 := VMW3676;
            END_IF;
          END_FOR;
        END_IF;
        (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
        VMW3687 := VMW3677 + 1;
        (* 借りた Z を返す *)
        Z6 := VMW3681;
        IF VMW3677 >= 32 THEN
          (* 空き表も尽きた。**ここで初めて走査する** *)
          (* --- 回収 (使い切ったときだけ走る) --- *)
          (* アドレスを載せる Z を 2 本借りる。確保の場所ごとに空きが違う *)
          VMW3681 := Z6;
          VMW3682 := Z7;
          (* 印と走査済みを消す *)
          FOR VMW3676 := 0 TO 31 DO
            Z6 := VMW3676 * 52 + 6012;
            D1Z6 := 0;
            D2Z6 := 0;
          END_FOR;
          (* ルート。レジスタ全 80 個と汎用グローバル 300 個 *)
          (* **窓ではなく物理的な全レジスタ。** 外側のフレームの値も生きている *)
          FOR VMW3676 := 0 TO 379 DO
            IF VMW3676 < 80 THEN
              Z7 := VMW3676 * 4 + 4076;
            ELSE
              Z7 := (VMW3676 - 80) * 4 + 4812;
            END_IF;
            VMW3678 := D0Z7;
            IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
              IF VMW3678 = 9 THEN
                (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                Z6 := (D1Z7) * 52 + 6012;
                IF D1Z6 = 0 THEN
                  D1Z6 := 8;
                  VMW3680 := 1;
                END_IF;
                Z6 := (D2Z7) * 52 + 6012;
                IF D1Z6 = 0 THEN
                  D1Z6 := 8;
                  VMW3680 := 1;
                END_IF;
              ELSIF VMW3678 = 10 THEN
                (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                IF D1Z7 > 0 THEN
                  Z6 := (D1Z7 - 1) * 52 + 6012;
                  IF D1Z6 = 0 THEN
                    D1Z6 := 10;
                    VMW3680 := 1;
                  END_IF;
                END_IF;
              ELSE
                (* 文字列と配列。値がそのままスロット番号 *)
                Z6 := (D1Z7) * 52 + 6012;
                IF D1Z6 = 0 THEN
                  D1Z6 := VMW3678;
                  VMW3680 := 1;
                END_IF;
              END_IF;
            END_IF;
          END_FOR;
          (* 確保してレジスタへ書くまでのスロット。**まだどこからも届かない** *)
          (* 1 つの命令で 2 つ取るところ (ハッシュ) で要る。0 なら無し *)
          IF VMW3679 > 0 THEN
            Z6 := (VMW3679 - 1) * 52 + 6012;
            IF D1Z6 = 0 THEN
              D1Z6 := 8;
              VMW3680 := 1;
            END_IF;
          END_IF;
          (* 到達性を伝播する。印の付いたスロットの中身も辿る *)
          (* **印が増えなくなったら空回りします。** 最悪 32 周 *)
          (* **BREAK は使いません。** 命令ループの BREAK と違って内側の FOR を *)
          (* 抜けるだけですが、エラーの BREAK と見分けが付かなくなります *)
          (* ルート走査で印が付いているので 1 周は回す *)
          VMW3680 := 1;
          FOR VMW3683 := 0 TO 31 DO
            IF VMW3680 <> 0 THEN
              VMW3680 := 0;
              FOR VMW3676 := 0 TO 31 DO
                Z6 := VMW3676 * 52 + 6012;
                (* 見出しのアドレスを覚える。印を付けるときに Z6 が壊れる *)
                VMW3684 := Z6;
                VMW3678 := D1Z6;
                IF VMW3678 <> 0 THEN
                  IF D2Z6 = 0 THEN
                    D2Z6 := 1;
                    (* 文字列の中身はバイト列。辿らない *)
                    IF VMW3678 <> 7 THEN
                      IF VMW3678 = 10 THEN
                        (* インスタンス変数は容量いっぱい使う *)
                        VMW3686 := 12;
                      ELSE
                        (* 配列は要素数まで *)
                        VMW3686 := D0Z6;
                      END_IF;
                      (* **要素数 0 では 1 つも見ない。** 書いていない要素を値スロットと *)
                      (* して読むと、前に入っていた文字列のバイト列が型タグに見え、 *)
                      (* プールの外へ印を書きに行くことがある *)
                      (* 符号なしなので 0 - 1 が 65535 になるのも同じ理由で避ける *)
                      IF VMW3686 > 0 THEN
                        VMW3686 := VMW3686 - 1;
                        (* 要素は値スロットの並び。ルートと同じ手で印を付ける *)
                        FOR VMW3685 := 0 TO VMW3686 DO
                          Z7 := VMW3684 + 4 + VMW3685 * 4;
                          VMW3678 := D0Z7;
                          IF (VMW3678 >= 7) AND (VMW3678 <= 10) THEN
                            IF VMW3678 = 9 THEN
                              (* 鍵と値で 2 本。**どちらも配列として印を付ける。** *)
                              (* 中身が値スロットの並びで、読み方はふつうの配列と同じ *)
                              Z6 := (D1Z7) * 52 + 6012;
                              IF D1Z6 = 0 THEN
                                D1Z6 := 8;
                                VMW3680 := 1;
                              END_IF;
                              Z6 := (D2Z7) * 52 + 6012;
                              IF D1Z6 = 0 THEN
                                D1Z6 := 8;
                                VMW3680 := 1;
                              END_IF;
                            ELSIF VMW3678 = 10 THEN
                              (* **値は スロット + 1。** 0 は main でスロットを持たない *)
                              IF D1Z7 > 0 THEN
                                Z6 := (D1Z7 - 1) * 52 + 6012;
                                IF D1Z6 = 0 THEN
                                  D1Z6 := 10;
                                  VMW3680 := 1;
                                END_IF;
                              END_IF;
                            ELSE
                              (* 文字列と配列。値がそのままスロット番号 *)
                              Z6 := (D1Z7) * 52 + 6012;
                              IF D1Z6 = 0 THEN
                                D1Z6 := VMW3678;
                                VMW3680 := 1;
                              END_IF;
                            END_IF;
                          END_IF;
                        END_FOR;
                      END_IF;
                    END_IF;
                  END_IF;
                END_IF;
              END_FOR;
            END_IF;
          END_FOR;
          (* **印はここから空き表になる。** しおりを先頭へ戻す *)
          VMW3687 := 0;
          (* 借りた Z を返す *)
          Z6 := VMW3681;
          Z7 := VMW3682;
          (* 空き表から配る。32 なら尽きた印 *)
          VMW3677 := 32;
          (* アドレスを載せる Z を 1 本借りる *)
          VMW3681 := Z6;
          (* しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする *)
          IF VMW3687 < 32 THEN
            FOR VMW3676 := VMW3687 TO 31 DO
              (* 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す *)
              Z6 := VMW3676 * 52 + 6012;
              (* **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に *)
              IF (VMW3677 >= 32) AND (D1Z6 = 0) THEN
                VMW3677 := VMW3676;
              END_IF;
            END_FOR;
          END_IF;
          (* しおりを次へ。見つからなければ上限の先 = 空き表は空 *)
          VMW3687 := VMW3677 + 1;
          (* 借りた Z を返す *)
          Z6 := VMW3681;
          IF VMW3677 >= 32 THEN
            (* 全スロットが生きている。回収しても足りない *)
            VMSTATUS := 3;
            VMERROR := 10;
            EXIT;
          END_IF;
        END_IF;
      ELSE
        (* まだ順に渡せる *)
        VMW3677 := VMARRAYSP;
      END_IF;
      Z3 := VMW3677 * 52 + 6012;
      D0Z3 := 0;
      (* 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない *)
      IF VMW3677 = VMARRAYSP THEN
        VMARRAYSP := VMARRAYSP + 1;
      END_IF;
      (* 組を写す。組の数 0 (空ハッシュ) では引き算もしない *)
      IF VMOPERANDB > 0 THEN
        Z4 := VMOPERANDB - 1;
        FOR Z5 := 0 TO Z4 DO
          Z6 := (VMOPERANDA + Z5 * 2) * 4 + VMREGBASE + 4000;   (* 鍵 *)
          Z7 := Z5 * 4 + Z2 + 4;
          VMSLOT[(Z7 - 4000) / 4].SLNUM := VMSLOT[(Z6 - 4000) / 4].SLNUM;
          VMSLOT[(Z7 - 4000) / 4].SLTAG := VMSLOT[(Z6 - 4000) / 4].SLTAG;
          Z6 := (VMOPERANDA + Z5 * 2 + 1) * 4 + VMREGBASE + 4000;   (* 値 *)
          Z7 := Z5 * 4 + Z3 + 4;
          VMSLOT[(Z7 - 4000) / 4].SLNUM := VMSLOT[(Z6 - 4000) / 4].SLNUM;
          VMSLOT[(Z7 - 4000) / 4].SLTAG := VMSLOT[(Z6 - 4000) / 4].SLTAG;
        END_FOR;
      END_IF;
      (* 写し終えたので要素数を入れる *)
      D0Z2 := VMOPERANDB;
      D0Z3 := VMOPERANDB;
      (* 鍵の配列の番号は守っていたところから戻す (スロット + 1) *)
      VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0 := VMW3679 - 1;   (* 鍵の配列 *)
      VMSLOTW[VMREGSLOT + VMOPERANDA].SLW1 := VMW3677;   (* 値の配列 *)
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 9;
      (* レジスタから届くようになったので守りを解く *)
      VMW3679 := 0;

    ELSIF VMCURRENTOPCODE = 87 THEN
      (* OP_BLOCK (BB): R[a] = 子 irep b から作ったブロック *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMEXT2 := 0;
      (* 実行中の irep の最初の子の番号に、親から見た子の番号を足す *)
      Z3 := VMCURIREP * 8 + VMIREPTABLE;
      Z4 := Z3 + 5;
      VMTEMP32 := ZR0Z4 + VMOPERANDB;
      IF VMTEMP32 >= VMNUMIREPS THEN
        (* 指す先の irep が無い *)
        VMSTATUS := 3;
        VMERROR := 7;
        EXIT;
      END_IF;
      VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0 := VMTEMP32;   (* 本体の irep *)
      Z4 := -1;
      IF VMFRAMESP > 0 THEN
        Z4 := VMFRAMESP - 1;
      END_IF;
      VMSLOTW[VMREGSLOT + VMOPERANDA].SLW1 := Z4;   (* 定義元のフレーム *)
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 12;

    ELSIF VMCURRENTOPCODE = 88 THEN
      (* OP_METHOD (BB): R[a] = 子 irep b への参照 *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMEXT2 := 0;
      (* 実行中の irep の最初の子の番号に、親から見た子の番号を足す *)
      Z3 := VMCURIREP * 8 + VMIREPTABLE;
      Z4 := Z3 + 5;
      VMTEMP32 := ZR0Z4 + VMOPERANDB;
      IF VMTEMP32 >= VMNUMIREPS THEN
        (* 指す先の irep が無い *)
        VMSTATUS := 3;
        VMERROR := 7;
        EXIT;
      END_IF;
      VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0 := VMTEMP32;   (* 本体の irep *)
      VMSLOTW[VMREGSLOT + VMOPERANDA].SLW1 := -1;   (* メソッドは外側を見ない *)
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 12;

    ELSIF VMCURRENTOPCODE = 92 THEN
      (* OP_CLASS (BB): R[a] = クラス symbols[b] *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMEXT2 := 0;
      (* シンボル表参照 (4ワード/エントリ) *)
      Z3 := VMOPERANDB * 4 + VMCURSYMBOLS;
      Z5 := ZR0Z3;   (* メソッド番号 *)
      Z7 := Z3 + 2;
      Z8 := ZR0Z7;   (* 引数の数 *)
      Z7 := Z3 + 3;
      Z4 := ZR0Z7;   (* シンボル種別 *)
      IF Z4 <> 6 THEN
        (* クラス名でないシンボルを定数として読もうとした *)
        VMSTATUS := 3;
        VMERROR := 3;
        EXIT;
      END_IF;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(Z5);   (* クラス番号 *)
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 13;

    ELSE
      (* 未知のオペコード: エラー *)
      VMSTATUS := 3;
      VMERROR := VMCURRENTOPCODE;
      EXIT;

    END_IF;
  ELSIF VMCURRENTOPCODE <= 105 THEN
    (* オペコード 0x5D - 0x69 *)
    IF VMCURRENTOPCODE = 94 THEN
      (* OP_EXEC (BB): クラス本体 (子 irep b) を R[a] を self として実行 *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMEXT2 := 0;
      (* 実行中の irep の最初の子の番号に、親から見た子の番号を足す *)
      Z3 := VMCURIREP * 8 + VMIREPTABLE;
      Z4 := Z3 + 5;
      VMTEMP32 := ZR0Z4 + VMOPERANDB;
      IF VMTEMP32 >= VMNUMIREPS THEN
        (* 指す先の irep が無い *)
        VMSTATUS := 3;
        VMERROR := 7;
        EXIT;
      END_IF;
      Z5 := VMTEMP32;   (* クラス本体の irep *)
      IF VMFRAMESP >= 16 THEN
        (* 呼び出しが深すぎる。PLC はメモリ固定なので上限で止めるしかない *)
        VMSTATUS := 3;
        VMERROR := 5;
        EXIT;
      END_IF;
      (* 戻り先を積む *)
      Z3 := VMFRAMESP * 10 + 396 + Z9;
      D0Z3 := VMPC;
      D1Z3 := VMCURIREP;
      D2Z3 := VMREGBASE;
      D4Z3 := -1;
      D5Z3 := 0;
      (* レジスタ窓をずらす。呼ばれた側の R[0] が呼んだ側の R[a] *)
      VMREGBASE := VMREGBASE + VMOPERANDA * 4;
      D3Z3 := VMREGBASE;   (* このフレームの窓 (OP_GETUPVAR が見る) *)
      VMFRAMESP := VMFRAMESP + 1;
      VMCALLARGC := 0;
      VMCURIREP := Z5;
      (* IREP テーブルから実行中の irep の情報を写す *)
      Z1 := Z5 * 8 + VMIREPTABLE;
      VMCURBYTECODE := ZR0Z1;
      VMBYTECODELEN := ZR1Z1;
      VMCURPOOL := ZR2Z1;
      VMCURSYMBOLS := ZR3Z1;
      VMNREGS := ZR4Z1;
      (* レジスタ窓が領域からはみ出さないこと *)
      VMTEMP32 := VMREGBASE + VMNREGS * 4;
      IF VMTEMP32 > 396 THEN
        VMSTATUS := 3;
        VMERROR := 5;
        EXIT;
      END_IF;
      VMPC := 0;

    ELSIF VMCURRENTOPCODE = 95 THEN
      (* OP_DEF (BB): メソッド表に symbols[b] = R[a+1] を登録 *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMOPERANDB := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      IF VMEXT2 <> 0 THEN
        (* OP_EXT2: b は 2 バイト (上位が先) *)
        Z3 := VMOPERANDB;
        Z4 := VMCODE[VMPC + VMCURBYTECODE];
        VMPC := VMPC + 1;
        VMOPERANDB := Z3 * 256 + Z4;
      END_IF;
      VMEXT2 := 0;
      (* シンボル表参照 (4ワード/エントリ) *)
      Z3 := VMOPERANDB * 4 + VMCURSYMBOLS;
      Z5 := ZR0Z3;   (* メソッド番号 *)
      Z7 := Z3 + 2;
      Z8 := ZR0Z7;   (* 引数の数 *)
      Z7 := Z3 + 3;
      Z4 := ZR0Z7;   (* シンボル種別 *)
      IF Z4 <> 2 THEN
        VMSTATUS := 3;
        VMERROR := 3;
        EXIT;
      END_IF;
      Z3 := Z3 + 1;
      Z5 := ZR0Z3;   (* ユーザー定義メソッドID *)
      IF Z5 = 0 THEN
        (* 組み込みと同じ名前は再定義できない *)
        VMSTATUS := 3;
        VMERROR := 3;
        EXIT;
      END_IF;
      IF VMSLOT[VMREGSLOT + VMOPERANDA + 1].SLTAG <> 12 THEN
        VMSTATUS := 3;
        VMERROR := 3;
        EXIT;
      END_IF;
      (* メソッド表 (クラス × 名前 => 本体の irep 番号) *)
      (* 探索の行。レシーバのクラス (main は 0 行目) *)
      Z6 := 0;
      IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 13 THEN
        Z6 := VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0;
      END_IF;
      IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 10 THEN
        (* オブジェクトは見出しのクラス番号。値は スロット + 1 (0 は main) *)
        IF VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0 <> 0 THEN
          Z6 := (VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0 - 1) * 52 + 6012;
          Z6 := D0Z6;
        END_IF;
      END_IF;
      Z6 := Z6 * 32;
      Z3 := Z6 + Z5 + 556 + Z9;
      D0Z3 := VMSLOTW[VMREGSLOT + VMOPERANDA + 1].SLW0;
      (* OP_DEF の戻り値はメソッド名の Symbol。トップレベルでは捨てられる *)
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(VMOPERANDB);
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 6;

    ELSIF VMCURRENTOPCODE = 98 THEN
      (* OP_SCLASS (B): R[a] = R[a] の特異クラス (クラスメソッドの定義先) *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 13 THEN
        (* クラス表 (クラス番号 => 特異クラスの番号) *)
        Z3 := VMIREPTABLE + 31672 + VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0;
        Z5 := ZR0Z3;   (* 特異クラスの番号 *)
        IF Z5 = 0 THEN
          (* このクラスに def self. が無い *)
          VMSTATUS := 3;
          VMERROR := 3;
          EXIT;
        END_IF;
        VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := INT_TO_DINT(Z5);
        VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 13;
      ELSE
        IF VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG = 10 THEN
          (* main だけ。ふつうのオブジェクトは特異メソッドを持てない *)
          IF VMSLOTW[VMREGSLOT + VMOPERANDA].SLW0 <> 0 THEN
            VMSTATUS := 3;
            VMERROR := 3;
            EXIT;
          END_IF;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := 0;
          VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := 13;
        ELSE
          VMSTATUS := 3;
          VMERROR := 3;
          EXIT;
        END_IF;
      END_IF;

    ELSIF VMCURRENTOPCODE = 99 THEN
      (* OP_TCLASS (B): R[a] = 定義先クラス (self。トップレベルは main) *)
      VMOPERANDA := VMCODE[VMPC + VMCURBYTECODE];
      VMPC := VMPC + 1;
      VMEXT2 := 0;
      (* 定義先は self。クラス本体ではそのクラス、トップレベルでは main *)
      VMSLOT[VMREGSLOT + VMOPERANDA].SLNUM := VMSLOT[VMREGSLOT + 0].SLNUM;
      VMSLOT[VMREGSLOT + VMOPERANDA].SLTAG := VMSLOT[VMREGSLOT + 0].SLTAG;

    ELSIF VMCURRENTOPCODE = 103 THEN
      (* OP_EXT2 (Z): 次の命令のオペランド b を 2 バイトで読む *)
      VMEXT2 := 0;
      (* 次の命令の b は 2 バイト (mruby の OP_EXT2) *)
      VMEXT2 := 1;

    ELSIF VMCURRENTOPCODE = 105 THEN
      (* OP_STOP (Z): VM 停止 *)
      VMEXT2 := 0;
      VMSTATUS := 2;
      EXIT;

    ELSE
      (* 未知のオペコード: エラー *)
      VMSTATUS := 3;
      VMERROR := VMCURRENTOPCODE;
      EXIT;

    END_IF;
  ELSE
    (* どの組の担当でもない番号 *)
    VMSTATUS := 3;
    VMERROR := VMCURRENTOPCODE;
    EXIT;
  END_IF;

  (* バイトコード範囲チェック *)
  IF VMPC >= VMBYTECODELEN THEN
    VMSTATUS := 2;
    EXIT;
  END_IF;

END_FOR;

(* インデックスレジスタの復元 *)
Z1 := VMZSAVE[0];
Z2 := VMZSAVE[1];
Z3 := VMZSAVE[2];
Z4 := VMZSAVE[3];
Z5 := VMZSAVE[4];
Z6 := VMZSAVE[5];
Z7 := VMZSAVE[6];
Z8 := VMZSAVE[7];
Z9 := VMZSAVE[8];