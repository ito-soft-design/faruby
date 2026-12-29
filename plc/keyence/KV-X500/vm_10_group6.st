// =======================================
// faRuby VM - オペコード 0x3D - 0x45
// =======================================
// 【自動生成】このファイルを直接編集しないでください。
//   定義: tools/opcode_table.rb
//   生成: tools/kvs_generator.rb  (rake vm_core)
//   編集した場合 test_kvs_generator.rb が失敗します。
//
// ラダーでの置き場所: 内側 FOR の中 (6 番目の群)
// 並び順と役割は vm_02_prologue.st の先頭にあります。

// 担当外の番号はここで素通りする。**判定はループの外に置く。**
// 見るのは上限だけ。61 未満は手前の群が実行して
// 65535 で潰しているので、ここには届かない
IF EM54:Z9 <= 69 THEN

  // 後ろの群がもう一度実行しないように潰す。**本体より先に置く。**
  // 本体は途中で BREAK することがあり、後ろに置くと通らない
  EM54:Z9 := 65535;

  // BREAK の相手 (1 回だけ回る)。抜けるとこのスクリプトが終わる
  FOR EM20:Z9 := 1 TO 1 DO

    IF EM6:Z9 = 61 THEN
      // OP_ADDI (BB): R[a] = R[a] + b
      Z1 := EM0:Z9 + EM33:Z9;
      EM7:Z9 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      Z1 := EM0:Z9 + EM33:Z9;
      EM8:Z9 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      IF EM72:Z9 <> 0 THEN
        // OP_EXT2: b は 2 バイト (上位が先)
        Z3 := EM8:Z9;
        Z1 := EM0:Z9 + EM33:Z9;
        Z4 := ZF98304:Z1;
        EM0:Z9 := EM0:Z9 + 1;
        EM8:Z9 := Z3 * 256 + Z4;
      END_IF;
      EM72:Z9 := 0;
      Z1 := EM7:Z9 * 4 + EM32:Z9 + Z9;
      IF EM0:Z1 = 5 THEN
        EM1.F:Z1 := EM1.F:Z1 + EM8:Z9;
        EM0:Z1 := 5;
      ELSE
        EM1.L:Z1 := EM1.L:Z1 + EM8:Z9;
        EM0:Z1 := 4;
      END_IF;

    ELSIF EM6:Z9 = 62 THEN
      // OP_SUB (B): R[a] = R[a] - R[a+1]
      Z1 := EM0:Z9 + EM33:Z9;
      EM7:Z9 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      EM72:Z9 := 0;
      Z1 := EM7:Z9 * 4 + EM32:Z9 + Z9;
      Z2 := (EM7:Z9 + 1) * 4 + EM32:Z9 + Z9;
      IF EM0:Z1 = 5 THEN
        IF EM0:Z2 = 5 THEN
          EM1.F:Z1 := EM1.F:Z1 - EM1.F:Z2;
          EM0:Z1 := 5;
        ELSE
          EM1.F:Z1 := EM1.F:Z1 - EM1.L:Z2;
          EM0:Z1 := 5;
        END_IF;
      ELSE
        IF EM0:Z2 = 5 THEN
          EM1.F:Z1 := EM1.L:Z1 - EM1.F:Z2;
          EM0:Z1 := 5;
        ELSE
          EM1.L:Z1 := EM1.L:Z1 - EM1.L:Z2;
          EM0:Z1 := 4;
        END_IF;
      END_IF;

    ELSIF EM6:Z9 = 63 THEN
      // OP_SUBI (BB): R[a] = R[a] - b
      Z1 := EM0:Z9 + EM33:Z9;
      EM7:Z9 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      Z1 := EM0:Z9 + EM33:Z9;
      EM8:Z9 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      IF EM72:Z9 <> 0 THEN
        // OP_EXT2: b は 2 バイト (上位が先)
        Z3 := EM8:Z9;
        Z1 := EM0:Z9 + EM33:Z9;
        Z4 := ZF98304:Z1;
        EM0:Z9 := EM0:Z9 + 1;
        EM8:Z9 := Z3 * 256 + Z4;
      END_IF;
      EM72:Z9 := 0;
      Z1 := EM7:Z9 * 4 + EM32:Z9 + Z9;
      IF EM0:Z1 = 5 THEN
        EM1.F:Z1 := EM1.F:Z1 - EM8:Z9;
        EM0:Z1 := 5;
      ELSE
        EM1.L:Z1 := EM1.L:Z1 - EM8:Z9;
        EM0:Z1 := 4;
      END_IF;

    ELSIF EM6:Z9 = 64 THEN
      // OP_MUL (B): R[a] = R[a] * R[a+1] (文字列なら繰り返し)
      Z1 := EM0:Z9 + EM33:Z9;
      EM7:Z9 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      EM72:Z9 := 0;
      Z1 := EM7:Z9 * 4 + EM32:Z9 + Z9;
      Z2 := (EM7:Z9 + 1) * 4 + EM32:Z9 + Z9;
      IF EM0:Z1 = 5 THEN
        IF EM0:Z2 = 5 THEN
          EM1.F:Z1 := EM1.F:Z1 * EM1.F:Z2;
          EM0:Z1 := 5;
        ELSE
          EM1.F:Z1 := EM1.F:Z1 * EM1.L:Z2;
          EM0:Z1 := 5;
        END_IF;
      ELSE
        IF EM0:Z2 = 5 THEN
          EM1.F:Z1 := EM1.L:Z1 * EM1.F:Z2;
          EM0:Z1 := 5;
        ELSE
          IF EM0:Z1 = 7 THEN
            IF EM0:Z2 <> 4 THEN
              // 繰り返す回数は整数だけ
              EM1:Z9 := 3;
              EM2:Z9 := 4;
              EXIT;
            END_IF;
            IF EM1.L:Z2 < 0 THEN
              // 負の回数。Ruby は ArgumentError
              EM1:Z9 := 3;
              EM2:Z9 := 4;
              EXIT;
            END_IF;
            IF EM1.L:Z2 > 96 THEN
              // 1 スロットに収まらない回数
              EM1:Z9 := 3;
              EM2:Z9 := 10;
              EXIT;
            END_IF;
            // プールの空きスロットを決める
            IF EM39:Z9 >= 32 THEN
              // 順に渡すぶんは尽きた。前の走査が残した空き表から配る
              // 空き表から配る。32 なら尽きた印
              EM3677:Z9 := 32;
              // アドレスを載せる Z を 1 本借りる
              EM3681:Z9 := Z6;
              // しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする
              IF EM3687:Z9 < 32 THEN
                FOR EM3676:Z9 := EM3687:Z9 TO 31 DO
                  // 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す
                  Z6 := EM3676:Z9 * 52 + 2012 + Z9;
                  // **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に
                  IF (EM3677:Z9 >= 32) AND (EM1:Z6 = 0) THEN
                    EM3677:Z9 := EM3676:Z9;
                  END_IF;
                END_FOR;
              END_IF;
              // しおりを次へ。見つからなければ上限の先 = 空き表は空
              EM3687:Z9 := EM3677:Z9 + 1;
              // 借りた Z を返す
              Z6 := EM3681:Z9;
              IF EM3677:Z9 >= 32 THEN
                // 空き表も尽きた。**ここで初めて走査する**
                // --- 回収 (使い切ったときだけ走る) ---
                // アドレスを載せる Z を 2 本借りる。確保の場所ごとに空きが違う
                EM3681:Z9 := Z6;
                EM3682:Z9 := Z7;
                // 印と走査済みを消す
                FOR EM3676:Z9 := 0 TO 31 DO
                  Z6 := EM3676:Z9 * 52 + 2012 + Z9;
                  EM1:Z6 := 0;
                  EM2:Z6 := 0;
                END_FOR;
                // ルート。レジスタ全 80 個と汎用グローバル 300 個
                // **窓ではなく物理的な全レジスタ。** 外側のフレームの値も生きている
                FOR EM3676:Z9 := 0 TO 379 DO
                  IF EM3676:Z9 < 80 THEN
                    Z7 := EM3676:Z9 * 4 + 76 + Z9;
                  ELSE
                    Z7 := (EM3676:Z9 - 80) * 4 + 812 + Z9;
                  END_IF;
                  EM3678:Z9 := EM0:Z7;
                  IF (EM3678:Z9 >= 7) AND (EM3678:Z9 <= 10) THEN
                    IF EM3678:Z9 = 9 THEN
                      // 鍵と値で 2 本。**どちらも配列として印を付ける。**
                      // 中身が値スロットの並びで、読み方はふつうの配列と同じ
                      Z6 := (EM1:Z7) * 52 + 2012 + Z9;
                      IF EM1:Z6 = 0 THEN
                        EM1:Z6 := 8;
                        EM3680:Z9 := 1;
                      END_IF;
                      Z6 := (EM2:Z7) * 52 + 2012 + Z9;
                      IF EM1:Z6 = 0 THEN
                        EM1:Z6 := 8;
                        EM3680:Z9 := 1;
                      END_IF;
                    ELSIF EM3678:Z9 = 10 THEN
                      // **値は スロット + 1。** 0 は main でスロットを持たない
                      IF EM1:Z7 > 0 THEN
                        Z6 := (EM1:Z7 - 1) * 52 + 2012 + Z9;
                        IF EM1:Z6 = 0 THEN
                          EM1:Z6 := 10;
                          EM3680:Z9 := 1;
                        END_IF;
                      END_IF;
                    ELSE
                      // 文字列と配列。値がそのままスロット番号
                      Z6 := (EM1:Z7) * 52 + 2012 + Z9;
                      IF EM1:Z6 = 0 THEN
                        EM1:Z6 := EM3678:Z9;
                        EM3680:Z9 := 1;
                      END_IF;
                    END_IF;
                  END_IF;
                END_FOR;
                // 確保してレジスタへ書くまでのスロット。**まだどこからも届かない**
                // 1 つの命令で 2 つ取るところ (ハッシュ) で要る。0 なら無し
                IF EM3679:Z9 > 0 THEN
                  Z6 := (EM3679:Z9 - 1) * 52 + 2012 + Z9;
                  IF EM1:Z6 = 0 THEN
                    EM1:Z6 := 8;
                    EM3680:Z9 := 1;
                  END_IF;
                END_IF;
                // 到達性を伝播する。印の付いたスロットの中身も辿る
                // **印が増えなくなったら空回りします。** 最悪 32 周
                // **BREAK は使いません。** 命令ループの BREAK と違って内側の FOR を
                // 抜けるだけですが、エラーの BREAK と見分けが付かなくなります
                // ルート走査で印が付いているので 1 周は回す
                EM3680:Z9 := 1;
                FOR EM3683:Z9 := 0 TO 31 DO
                  IF EM3680:Z9 <> 0 THEN
                    EM3680:Z9 := 0;
                    FOR EM3676:Z9 := 0 TO 31 DO
                      Z6 := EM3676:Z9 * 52 + 2012 + Z9;
                      // 見出しのアドレスを覚える。印を付けるときに Z6 が壊れる
                      EM3684:Z9 := Z6;
                      EM3678:Z9 := EM1:Z6;
                      IF EM3678:Z9 <> 0 THEN
                        IF EM2:Z6 = 0 THEN
                          EM2:Z6 := 1;
                          // 文字列の中身はバイト列。辿らない
                          IF EM3678:Z9 <> 7 THEN
                            IF EM3678:Z9 = 10 THEN
                              // インスタンス変数は容量いっぱい使う
                              EM3686:Z9 := 12;
                            ELSE
                              // 配列は要素数まで
                              EM3686:Z9 := EM0:Z6;
                            END_IF;
                            // **要素数 0 では 1 つも見ない。** 書いていない要素を値スロットと
                            // して読むと、前に入っていた文字列のバイト列が型タグに見え、
                            // プールの外へ印を書きに行くことがある
                            // 符号なしなので 0 - 1 が 65535 になるのも同じ理由で避ける
                            IF EM3686:Z9 > 0 THEN
                              EM3686:Z9 := EM3686:Z9 - 1;
                              // 要素は値スロットの並び。ルートと同じ手で印を付ける
                              FOR EM3685:Z9 := 0 TO EM3686:Z9 DO
                                Z7 := EM3684:Z9 + 4 + EM3685:Z9 * 4;
                                EM3678:Z9 := EM0:Z7;
                                IF (EM3678:Z9 >= 7) AND (EM3678:Z9 <= 10) THEN
                                  IF EM3678:Z9 = 9 THEN
                                    // 鍵と値で 2 本。**どちらも配列として印を付ける。**
                                    // 中身が値スロットの並びで、読み方はふつうの配列と同じ
                                    Z6 := (EM1:Z7) * 52 + 2012 + Z9;
                                    IF EM1:Z6 = 0 THEN
                                      EM1:Z6 := 8;
                                      EM3680:Z9 := 1;
                                    END_IF;
                                    Z6 := (EM2:Z7) * 52 + 2012 + Z9;
                                    IF EM1:Z6 = 0 THEN
                                      EM1:Z6 := 8;
                                      EM3680:Z9 := 1;
                                    END_IF;
                                  ELSIF EM3678:Z9 = 10 THEN
                                    // **値は スロット + 1。** 0 は main でスロットを持たない
                                    IF EM1:Z7 > 0 THEN
                                      Z6 := (EM1:Z7 - 1) * 52 + 2012 + Z9;
                                      IF EM1:Z6 = 0 THEN
                                        EM1:Z6 := 10;
                                        EM3680:Z9 := 1;
                                      END_IF;
                                    END_IF;
                                  ELSE
                                    // 文字列と配列。値がそのままスロット番号
                                    Z6 := (EM1:Z7) * 52 + 2012 + Z9;
                                    IF EM1:Z6 = 0 THEN
                                      EM1:Z6 := EM3678:Z9;
                                      EM3680:Z9 := 1;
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
                // **印はここから空き表になる。** しおりを先頭へ戻す
                EM3687:Z9 := 0;
                // 借りた Z を返す
                Z6 := EM3681:Z9;
                Z7 := EM3682:Z9;
                // 空き表から配る。32 なら尽きた印
                EM3677:Z9 := 32;
                // アドレスを載せる Z を 1 本借りる
                EM3681:Z9 := Z6;
                // しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする
                IF EM3687:Z9 < 32 THEN
                  FOR EM3676:Z9 := EM3687:Z9 TO 31 DO
                    // 見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す
                    Z6 := EM3676:Z9 * 52 + 2012 + Z9;
                    // **まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に
                    IF (EM3677:Z9 >= 32) AND (EM1:Z6 = 0) THEN
                      EM3677:Z9 := EM3676:Z9;
                    END_IF;
                  END_FOR;
                END_IF;
                // しおりを次へ。見つからなければ上限の先 = 空き表は空
                EM3687:Z9 := EM3677:Z9 + 1;
                // 借りた Z を返す
                Z6 := EM3681:Z9;
                IF EM3677:Z9 >= 32 THEN
                  // 全スロットが生きている。回収しても足りない
                  EM1:Z9 := 3;
                  EM2:Z9 := 10;
                  EXIT;
                END_IF;
              END_IF;
            ELSE
              // まだ順に渡せる
              EM3677:Z9 := EM39:Z9;
            END_IF;
            EM47:Z9 := EM1.L:Z2;   // 繰り返す回数
            Z4 := EM1.L:Z1;
            Z4 := Z4 * 52 + 2012 + Z9;
            EM18.L:Z9 := EM0:Z4;   // 元のバイト数
            // 1 スロットに収まること
            Z6 := EM18.L:Z9 * EM47:Z9;
            IF Z6 > 96 THEN
              EM1:Z9 := 3;
              EM2:Z9 := 10;
              EXIT;
            END_IF;
            Z3 := EM3677:Z9 * 52 + 2012 + Z9;
            EM0:Z3 := 0;
            EM16.L:Z9 := 0;   // 新しいスロットは空から始める
            IF EM47:Z9 > 0 THEN
              // 回数のぶん継ぎ足す。**元も先も Z4 / Z3 のまま変わりません**
              FOR EM42:Z9 := 1 TO EM47:Z9 DO
                IF EM18.L:Z9 > 0 THEN
                  Z6 := EM18.L:Z9;
                  Z6 := Z6 - 1;
                  FOR Z5 := 0 TO Z6 DO
                    // 継ぎ足す元のバイトを 1 つ取り出す
                    Z7 := Z5 / 2;
                    Z8 := Z7 + Z4 + 4;
                    Z8 := EM0:Z8;
                    Z7 := Z7 * 2;
                    IF Z5 = Z7 THEN
                      // 偶数の位置は上位バイト
                      Z8 := Z8 / 256;
                    ELSE
                      // 奇数の位置は下位バイト
                      Z7 := Z8 / 256;
                      Z8 := Z8 - Z7 * 256;
                    END_IF;
                    // 書き先の位置 (継ぎ足す先の長さ + 何バイト目か)
                    EM44:Z9 := EM16.L:Z9 + Z5;
                    Z7 := EM44:Z9;
                    Z7 := Z7 / 2;
                    Z7 := Z7 + Z3 + 4;
                    EM45:Z9 := EM44:Z9 / 2;
                    EM45:Z9 := EM45:Z9 * 2;
                    IF EM44:Z9 = EM45:Z9 THEN
                      // 偶数。下位バイトは 0 にしておく (次のバイトか詰め物が入る)
                      EM0:Z7 := Z8 * 256;
                    ELSE
                      // 奇数。上位バイトを残して下位に入れる
                      EM45:Z9 := EM0:Z7;
                      EM45:Z9 := EM45:Z9 / 256;
                      EM0:Z7 := EM45:Z9 * 256 + Z8;
                    END_IF;
                  END_FOR;
                END_IF;
                // 長さを更新する
                EM16.L:Z9 := EM16.L:Z9 + EM18.L:Z9;
                EM0:Z3 := EM16.L:Z9;
              END_FOR;
            END_IF;
            EM1.L:Z1 := EM3677:Z9;   // スロット番号
            EM0:Z1 := 7;
            // 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない
            IF EM3677:Z9 = EM39:Z9 THEN
              EM39:Z9 := EM39:Z9 + 1;
            END_IF;
          ELSE
            EM1.L:Z1 := EM1.L:Z1 * EM1.L:Z2;
            EM0:Z1 := 4;
          END_IF;
        END_IF;
      END_IF;

    ELSIF EM6:Z9 = 65 THEN
      // OP_DIV (B): R[a] = R[a] / R[a+1]
      Z1 := EM0:Z9 + EM33:Z9;
      EM7:Z9 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      EM72:Z9 := 0;
      Z1 := EM7:Z9 * 4 + EM32:Z9 + Z9;
      Z2 := (EM7:Z9 + 1) * 4 + EM32:Z9 + Z9;
      IF EM0:Z1 = 5 THEN
        IF EM0:Z2 = 5 THEN
          IF EM1.F:Z2 <> 0 THEN
            EM1.F:Z1 := EM1.F:Z1 / EM1.F:Z2;
          ELSE
            // 0 除算。KV の / は CR2012 を出すため実行せず、
            // IEEE754 の無限大 / 非数のビット列を直接置く
            // 代入先は被除数と同じレジスタなので、先に符号から上位ワードを決める。
            // 被除数を書き換えてから符号を見ると、低位ワードを消した時点で
            // 整数の 1-65535 が 0 になり、+Infinity が NaN になる
            EM16:Z9 := 32704;   // 既定は NaN (0.0 / 0.0)
            IF EM1.F:Z1 > 0 THEN
              EM16:Z9 := 32640;   // +Infinity
            END_IF;
            IF EM1.F:Z1 < 0 THEN
              EM16:Z9 := 65408;   // -Infinity
            END_IF;
            EM1:Z1 := 0;
            EM2:Z1 := EM16:Z9;
          END_IF;
          EM0:Z1 := 5;
        ELSE
          IF EM1.L:Z2 <> 0 THEN
            EM1.F:Z1 := EM1.F:Z1 / EM1.L:Z2;
          ELSE
            // 0 除算。KV の / は CR2012 を出すため実行せず、
            // IEEE754 の無限大 / 非数のビット列を直接置く
            // 代入先は被除数と同じレジスタなので、先に符号から上位ワードを決める。
            // 被除数を書き換えてから符号を見ると、低位ワードを消した時点で
            // 整数の 1-65535 が 0 になり、+Infinity が NaN になる
            EM16:Z9 := 32704;   // 既定は NaN (0.0 / 0.0)
            IF EM1.F:Z1 > 0 THEN
              EM16:Z9 := 32640;   // +Infinity
            END_IF;
            IF EM1.F:Z1 < 0 THEN
              EM16:Z9 := 65408;   // -Infinity
            END_IF;
            EM1:Z1 := 0;
            EM2:Z1 := EM16:Z9;
          END_IF;
          EM0:Z1 := 5;
        END_IF;
      ELSE
        IF EM0:Z2 = 5 THEN
          IF EM1.F:Z2 <> 0 THEN
            EM1.F:Z1 := EM1.L:Z1 / EM1.F:Z2;
          ELSE
            // 0 除算。KV の / は CR2012 を出すため実行せず、
            // IEEE754 の無限大 / 非数のビット列を直接置く
            // 代入先は被除数と同じレジスタなので、先に符号から上位ワードを決める。
            // 被除数を書き換えてから符号を見ると、低位ワードを消した時点で
            // 整数の 1-65535 が 0 になり、+Infinity が NaN になる
            EM16:Z9 := 32704;   // 既定は NaN (0.0 / 0.0)
            IF EM1.L:Z1 > 0 THEN
              EM16:Z9 := 32640;   // +Infinity
            END_IF;
            IF EM1.L:Z1 < 0 THEN
              EM16:Z9 := 65408;   // -Infinity
            END_IF;
            EM1:Z1 := 0;
            EM2:Z1 := EM16:Z9;
          END_IF;
          EM0:Z1 := 5;
        ELSE
          IF EM1.L:Z2 <> 0 THEN
            // Ruby の整数除算は切り下げ。KV の / は0方向へ切り捨てるため補正する
            EM16.L:Z9 := EM1.L:Z1;   // 被除数を退避
            EM1.L:Z1 := EM1.L:Z1 / EM1.L:Z2;
            EM18.L:Z9 := EM16.L:Z9 - EM1.L:Z1 * EM1.L:Z2;   // 余り
            IF EM18.L:Z9 <> 0 THEN
              // 符号が異なるときだけ切り下げになる
              IF EM16.L:Z9 < 0 THEN
                IF EM1.L:Z2 > 0 THEN
                  EM1.L:Z1 := EM1.L:Z1 - 1;
                END_IF;
              ELSE
                IF EM1.L:Z2 < 0 THEN
                  EM1.L:Z1 := EM1.L:Z1 - 1;
                END_IF;
              END_IF;
            END_IF;
            EM0:Z1 := 4;
          ELSE
            EM1:Z9 := 3;
            EM2:Z9 := 1;
            EXIT;
          END_IF;
        END_IF;
      END_IF;

    ELSIF EM6:Z9 = 66 THEN
      // OP_EQ (B): R[a] = (R[a] == R[a+1]) ? true : false
      Z1 := EM0:Z9 + EM33:Z9;
      EM7:Z9 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      EM72:Z9 := 0;
      Z1 := EM7:Z9 * 4 + EM32:Z9 + Z9;
      Z2 := (EM7:Z9 + 1) * 4 + EM32:Z9 + Z9;
      // 数値は型が違っても値で比べる (Ruby では 1 == 1.0 は真)
      // 数値以外は型と値の両方が一致したときだけ真 (nil == false は偽)
      // 結果を R[a] に書くと比較元が壊れるため、先に判定してから代入する
      EM16:Z9 := 0;
      // シンボルや配列のタグは 4 より大きいので、上限も見ないと
      // 番号やスロット番号が数値として比べられてしまう
      Z3 := 0;
      IF (EM0:Z1 >= 4) AND (EM0:Z1 <= 5) THEN
        Z3 := 1;
      END_IF;
      Z4 := 0;
      IF (EM0:Z2 >= 4) AND (EM0:Z2 <= 5) THEN
        Z4 := 1;
      END_IF;
      IF Z3 = 1 THEN
        IF Z4 = 1 THEN
          IF EM0:Z1 = 5 THEN
            IF EM0:Z2 = 5 THEN
              IF EM1.F:Z1 = EM1.F:Z2 THEN
                EM16:Z9 := 1;
              END_IF;
            ELSE
              IF EM1.F:Z1 = EM1.L:Z2 THEN
                EM16:Z9 := 1;
              END_IF;
            END_IF;
          ELSE
            IF EM0:Z2 = 5 THEN
              IF EM1.L:Z1 = EM1.F:Z2 THEN
                EM16:Z9 := 1;
              END_IF;
            ELSE
              IF EM1.L:Z1 = EM1.L:Z2 THEN
                EM16:Z9 := 1;
              END_IF;
            END_IF;
          END_IF;
        ELSE
          // 数値と非数値は等しくない
        END_IF;
      ELSE
        IF EM0:Z1 = EM0:Z2 THEN
          IF EM0:Z1 = 7 THEN
            // 文字列は中身で比べる。スロット番号ではない
            // Z3 を借りる。返すまでの間に呼ぶ側の値を壊さないため
            EM46:Z9 := Z3;
            EM43:Z9 := 0;
            Z3 := EM1.L:Z1;
            Z3 := Z3 * 52 + 2012 + Z9;
            EM44:Z9 := EM0:Z3;   // バイト数
            Z3 := EM1.L:Z2;
            Z3 := Z3 * 52 + 2012 + Z9;
            IF EM44:Z9 = EM0:Z3 THEN
              // バイト数が同じ。ここから中身を見る
              EM43:Z9 := 1;
              EM45:Z9 := EM44:Z9 + 1;
              EM45:Z9 := EM45:Z9 / 2;   // ワード数
              IF EM45:Z9 > 0 THEN
                EM45:Z9 := EM45:Z9 - 1;
                FOR EM42:Z9 := 0 TO EM45:Z9 DO
                  Z3 := EM1.L:Z1;
                  Z3 := Z3 * 52 + 2012 + Z9;
                  Z3 := EM42:Z9 + Z3 + 4;
                  EM44:Z9 := EM0:Z3;
                  Z3 := EM1.L:Z2;
                  Z3 := Z3 * 52 + 2012 + Z9;
                  Z3 := EM42:Z9 + Z3 + 4;
                  IF EM44:Z9 <> EM0:Z3 THEN
                    EM43:Z9 := 0;
                  END_IF;
                END_FOR;
              END_IF;
            END_IF;
            // 借りた Z3 を返す
            Z3 := EM46:Z9;
            IF EM43:Z9 = 1 THEN
              EM16:Z9 := 1;
            END_IF;
          ELSE
            IF EM1.L:Z1 = EM1.L:Z2 THEN
              EM16:Z9 := 1;
            END_IF;
          END_IF;
        END_IF;
      END_IF;
      IF EM16:Z9 = 1 THEN
        EM1.L:Z1 := 1;
        EM0:Z1 := 3;
      ELSE
        EM1.L:Z1 := 0;
        EM0:Z1 := 2;
      END_IF;

    ELSIF EM6:Z9 = 67 THEN
      // OP_LT (B): R[a] = (R[a] < R[a+1]) ? true : false
      Z1 := EM0:Z9 + EM33:Z9;
      EM7:Z9 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      EM72:Z9 := 0;
      Z1 := EM7:Z9 * 4 + EM32:Z9 + Z9;
      Z2 := (EM7:Z9 + 1) * 4 + EM32:Z9 + Z9;
      IF EM0:Z1 = 5 THEN
        IF EM0:Z2 = 5 THEN
          IF EM1.F:Z1 < EM1.F:Z2 THEN
            EM1.L:Z1 := 1;
            EM0:Z1 := 3;
          ELSE
            EM1.L:Z1 := 0;
            EM0:Z1 := 2;
          END_IF;
        ELSE
          IF EM1.F:Z1 < EM1.L:Z2 THEN
            EM1.L:Z1 := 1;
            EM0:Z1 := 3;
          ELSE
            EM1.L:Z1 := 0;
            EM0:Z1 := 2;
          END_IF;
        END_IF;
      ELSE
        IF EM0:Z2 = 5 THEN
          IF EM1.L:Z1 < EM1.F:Z2 THEN
            EM1.L:Z1 := 1;
            EM0:Z1 := 3;
          ELSE
            EM1.L:Z1 := 0;
            EM0:Z1 := 2;
          END_IF;
        ELSE
          IF EM1.L:Z1 < EM1.L:Z2 THEN
            EM1.L:Z1 := 1;
            EM0:Z1 := 3;
          ELSE
            EM1.L:Z1 := 0;
            EM0:Z1 := 2;
          END_IF;
        END_IF;
      END_IF;

    ELSIF EM6:Z9 = 68 THEN
      // OP_LE (B): R[a] = (R[a] <= R[a+1]) ? true : false
      Z1 := EM0:Z9 + EM33:Z9;
      EM7:Z9 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      EM72:Z9 := 0;
      Z1 := EM7:Z9 * 4 + EM32:Z9 + Z9;
      Z2 := (EM7:Z9 + 1) * 4 + EM32:Z9 + Z9;
      IF EM0:Z1 = 5 THEN
        IF EM0:Z2 = 5 THEN
          IF EM1.F:Z1 <= EM1.F:Z2 THEN
            EM1.L:Z1 := 1;
            EM0:Z1 := 3;
          ELSE
            EM1.L:Z1 := 0;
            EM0:Z1 := 2;
          END_IF;
        ELSE
          IF EM1.F:Z1 <= EM1.L:Z2 THEN
            EM1.L:Z1 := 1;
            EM0:Z1 := 3;
          ELSE
            EM1.L:Z1 := 0;
            EM0:Z1 := 2;
          END_IF;
        END_IF;
      ELSE
        IF EM0:Z2 = 5 THEN
          IF EM1.L:Z1 <= EM1.F:Z2 THEN
            EM1.L:Z1 := 1;
            EM0:Z1 := 3;
          ELSE
            EM1.L:Z1 := 0;
            EM0:Z1 := 2;
          END_IF;
        ELSE
          IF EM1.L:Z1 <= EM1.L:Z2 THEN
            EM1.L:Z1 := 1;
            EM0:Z1 := 3;
          ELSE
            EM1.L:Z1 := 0;
            EM0:Z1 := 2;
          END_IF;
        END_IF;
      END_IF;

    ELSIF EM6:Z9 = 69 THEN
      // OP_GT (B): R[a] = (R[a] > R[a+1]) ? true : false
      Z1 := EM0:Z9 + EM33:Z9;
      EM7:Z9 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      EM72:Z9 := 0;
      Z1 := EM7:Z9 * 4 + EM32:Z9 + Z9;
      Z2 := (EM7:Z9 + 1) * 4 + EM32:Z9 + Z9;
      IF EM0:Z1 = 5 THEN
        IF EM0:Z2 = 5 THEN
          IF EM1.F:Z1 > EM1.F:Z2 THEN
            EM1.L:Z1 := 1;
            EM0:Z1 := 3;
          ELSE
            EM1.L:Z1 := 0;
            EM0:Z1 := 2;
          END_IF;
        ELSE
          IF EM1.F:Z1 > EM1.L:Z2 THEN
            EM1.L:Z1 := 1;
            EM0:Z1 := 3;
          ELSE
            EM1.L:Z1 := 0;
            EM0:Z1 := 2;
          END_IF;
        END_IF;
      ELSE
        IF EM0:Z2 = 5 THEN
          IF EM1.L:Z1 > EM1.F:Z2 THEN
            EM1.L:Z1 := 1;
            EM0:Z1 := 3;
          ELSE
            EM1.L:Z1 := 0;
            EM0:Z1 := 2;
          END_IF;
        ELSE
          IF EM1.L:Z1 > EM1.L:Z2 THEN
            EM1.L:Z1 := 1;
            EM0:Z1 := 3;
          ELSE
            EM1.L:Z1 := 0;
            EM0:Z1 := 2;
          END_IF;
        END_IF;
      END_IF;

    ELSE
      // 未知のオペコード: エラー
      EM1:Z9 := 3;
      EM2:Z9 := EM6:Z9;
      EXIT;

    END_IF;

    // バイトコード範囲チェック
    IF EM0:Z9 >= EM10:Z9 THEN
      EM1:Z9 := 2;
      EXIT;
    END_IF;

  END_FOR;
END_IF;
