// =======================================
// faRuby VM - オペコード 0x1D - 0x27
// =======================================
// 【自動生成】このファイルを直接編集しないでください。
//   定義: tools/opcode_table.rb
//   生成: tools/kvs_generator.rb  (rake vm_core)
//   編集した場合 test_kvs_generator.rb が失敗します。
//
// ラダーでの置き場所: 内側 FOR の中 (4 番目の群)
// 並び順と役割は vm_02_prologue.st の先頭にあります。

// 担当外の番号はここで素通りする。**判定はループの外に置く。**
// 見るのは上限だけ。29 未満は手前の群が実行して
// 65535 で潰しているので、ここには届かない
IF EM54:Z9 <= 39 THEN

  // 後ろの群がもう一度実行しないように潰す。**本体より先に置く。**
  // 本体は途中で BREAK することがあり、後ろに置くと通らない
  EM54:Z9 := 65535;

  // BREAK の相手 (1 回だけ回る)。抜けるとこのスクリプトが終わる
  FOR EM20:Z9 := 1 TO 1 DO

    IF EM6:Z9 = 29 THEN
      // OP_GETCONST (BB): R[a] = 定数 symbols[b] (クラス名か利用者の定数)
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
      // シンボル表参照 (4ワード/エントリ)
      Z3 := EM8:Z9 * 4 + EM35:Z9;
      Z4 := Z3 + 1;
      Z5 := ZF98304:Z3;
      Z6 := ZF98304:Z4;
      Z7 := Z3 + 2;
      Z8 := ZF98304:Z7;
      Z7 := Z3 + 3;
      Z1 := ZF98304:Z7;   // シンボル種別
      Z2 := EM7:Z9 * 4 + EM32:Z9 + Z9;
      IF Z1 = 6 THEN
        // クラス名。実行時に作らないので番号を置くだけ
        EM1.L:Z2 := Z5;   // クラス番号
        EM0:Z2 := 13;
      ELSE
        IF Z1 = 8 THEN
          // 組み込みクラス (Array / Hash)。番号を置くだけ
          EM1.L:Z2 := Z5;   // 組み込みクラス番号
          EM0:Z2 := 14;
        ELSE
          IF Z1 = 5 THEN
            // 定数は値スロット。型タグごと写す
            Z3 := Z6;
            EM1.L:Z2 := EM1.L:Z3;
            EM0:Z2 := EM0:Z3;
          ELSE
            // クラスでも定数でもないシンボルを定数として読もうとした
            EM1:Z9 := 3;
            EM2:Z9 := 3;
            EXIT;
          END_IF;
        END_IF;
      END_IF;

    ELSIF EM6:Z9 = 30 THEN
      // OP_SETCONST (BB): 定数 symbols[b] = R[a] (設定なら VM 状態へ)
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
      // シンボル表参照 (4ワード/エントリ)
      Z3 := EM8:Z9 * 4 + EM35:Z9;
      Z4 := Z3 + 1;
      Z5 := ZF98304:Z3;
      Z6 := ZF98304:Z4;
      Z7 := Z3 + 2;
      Z8 := ZF98304:Z7;
      Z7 := Z3 + 3;
      Z1 := ZF98304:Z7;   // シンボル種別
      Z2 := EM7:Z9 * 4 + EM32:Z9 + Z9;
      IF Z1 = 3 THEN
        IF Z5 = 1 THEN
          // 固定長でデバイスへ書いたときの余りを埋めるバイト
          EM41:Z9 := EM1.L:Z2;
        END_IF;
      ELSE
        IF Z1 = 5 THEN
          // 利用者の定数は値スロット。型タグごと写す
          Z3 := Z6;
          EM1.L:Z3 := EM1.L:Z2;
          EM0:Z3 := EM0:Z2;
        END_IF;
      END_IF;

    ELSIF EM6:Z9 = 33 THEN
      // OP_GETUPVAR (BBB): R[a] = 外側 c 段の R[b]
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
      Z1 := EM0:Z9 + EM33:Z9;
      EM9:Z9 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      EM72:Z9 := 0;
      IF EM31:Z9 = 0 THEN
        // トップレベルには外側が無い
        EM1:Z9 := 3;
        EM2:Z9 := 8;
        EXIT;
      END_IF;
      // 定義元のフレームを c 段たどる
      Z3 := (EM31:Z9 - 1) * 10 + 396 + Z9;
      Z4 := EM4:Z3;
      EM16:Z9 := 0;   // 鎖が尽きた印
      IF EM9:Z9 > 0 THEN
        FOR Z5 := 1 TO EM9:Z9 DO
          IF Z4 = 65535 THEN
            EM16:Z9 := 1;
          ELSE
            Z3 := Z4 * 10 + 396 + Z9;
            Z4 := EM4:Z3;
          END_IF;
        END_FOR;
      END_IF;
      IF EM16:Z9 <> 0 THEN
        // 指定された段数だけ遡れなかった
        EM1:Z9 := 3;
        EM2:Z9 := 8;
        EXIT;
      END_IF;
      // たどり着いたフレームのレジスタ窓。FRAME_NONE ならトップレベル
      Z6 := 76;
      IF Z4 <> 65535 THEN
        Z3 := Z4 * 10 + 396 + Z9;
        Z6 := EM3:Z3;
      END_IF;
      Z3 := EM8:Z9 * 4 + Z6 + Z9;
      Z1 := EM7:Z9 * 4 + EM32:Z9 + Z9;
      EM1.L:Z1 := EM1.L:Z3;
      EM0:Z1 := EM0:Z3;

    ELSIF EM6:Z9 = 34 THEN
      // OP_SETUPVAR (BBB): 外側 c 段の R[b] = R[a]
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
      Z1 := EM0:Z9 + EM33:Z9;
      EM9:Z9 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      EM72:Z9 := 0;
      Z1 := EM7:Z9 * 4 + EM32:Z9 + Z9;
      IF EM31:Z9 = 0 THEN
        // トップレベルには外側が無い
        EM1:Z9 := 3;
        EM2:Z9 := 8;
        EXIT;
      END_IF;
      // 定義元のフレームを c 段たどる
      Z3 := (EM31:Z9 - 1) * 10 + 396 + Z9;
      Z4 := EM4:Z3;
      EM16:Z9 := 0;   // 鎖が尽きた印
      IF EM9:Z9 > 0 THEN
        FOR Z5 := 1 TO EM9:Z9 DO
          IF Z4 = 65535 THEN
            EM16:Z9 := 1;
          ELSE
            Z3 := Z4 * 10 + 396 + Z9;
            Z4 := EM4:Z3;
          END_IF;
        END_FOR;
      END_IF;
      IF EM16:Z9 <> 0 THEN
        // 指定された段数だけ遡れなかった
        EM1:Z9 := 3;
        EM2:Z9 := 8;
        EXIT;
      END_IF;
      // たどり着いたフレームのレジスタ窓。FRAME_NONE ならトップレベル
      Z6 := 76;
      IF Z4 <> 65535 THEN
        Z3 := Z4 * 10 + 396 + Z9;
        Z6 := EM3:Z3;
      END_IF;
      Z3 := EM8:Z9 * 4 + Z6 + Z9;
      EM1.L:Z3 := EM1.L:Z1;
      EM0:Z3 := EM0:Z1;

    ELSIF EM6:Z9 = 35 THEN
      // OP_GETIDX (B): R[a] = R[a][R[a+1]] (デバイス・配列・文字列)
      Z1 := EM0:Z9 + EM33:Z9;
      EM7:Z9 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      EM72:Z9 := 0;
      Z1 := EM7:Z9 * 4 + EM32:Z9 + Z9;
      Z2 := (EM7:Z9 + 1) * 4 + EM32:Z9 + Z9;
      IF EM0:Z1 = 11 THEN
        // デバイス参照から種別・幅・アドレスを取り出す
        Z8 := EM2:Z1 / 16;   // アクセス幅
        Z5 := EM2:Z1 - Z8 * 16;   // デバイス種別
        // アドレス = ベース + 添字。範囲外は黙って別の場所を読み書きしてしまうため弾く
        // **上も下も同じエラーなので 1 つの条件で見ます** (`in_range`)
        EM16.L:Z9 := EM1:Z1 + EM1.L:Z2;
        IF (EM16.L:Z9 >= 0) AND (EM16.L:Z9 <= 65535) THEN
          Z6 := EM16.L:Z9;
        ELSE
          EM1:Z9 := 3;
          EM2:Z9 := 2;
          EXIT;
        END_IF;
        IF Z8 >= 6 THEN
          // 文字列を読めるのは EM / DM / ZF だけ
          // **この検査は FOR の外に置く。** 中の BREAK は FOR を抜けるだけで
          // 命令ループから出られず、エラーを書いてもそのまま走り続ける
          IF Z5 > 2 THEN
            EM1:Z9 := 3;
            EM2:Z9 := 2;
            EXIT;
          END_IF;
          EM44:Z9 := Z8 / 16;   // 桁数 = バイト数
          IF EM44:Z9 = 0 THEN
            // 桁の無い T は読めない。長さが決まらない
            EM1:Z9 := 3;
            EM2:Z9 := 2;
            EXIT;
          END_IF;
          IF EM44:Z9 > 96 THEN
            // 1 スロットに収まらない桁数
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
          Z3 := EM3677:Z9 * 52 + 2012 + Z9;
          EM0:Z3 := EM44:Z9;
          // ワード単位で写す。並びが同じなので詰め替えは要らない
          EM45:Z9 := EM44:Z9 + 1;
          EM45:Z9 := EM45:Z9 / 2;   // ワード数
          IF EM45:Z9 > 0 THEN
            EM45:Z9 := EM45:Z9 - 1;
            FOR EM42:Z9 := 0 TO EM45:Z9 DO
              Z4 := EM42:Z9 + Z6;   // デバイスの位置
              // ワードデバイスから 1 ワード。種別は FOR に入る前に検査済み
              IF Z5 = 0 THEN
                Z7 := EM0.U:Z4;
              ELSIF Z5 = 1 THEN
                Z7 := DM0.U:Z4;
              ELSE
                Z7 := ZF0.U:Z4;
              END_IF;
              Z4 := EM42:Z9 + Z3 + 4;
              EM0:Z4 := Z7;
            END_FOR;
          END_IF;
          // 桁が奇数なら最後のワードの下位バイトは桁の外。0 にして中身に混ぜない
          // 残すと同じ中身どうしの == がワード単位の比較で外れる
          EM45:Z9 := EM44:Z9 / 2;
          EM43:Z9 := EM45:Z9 * 2;
          IF EM44:Z9 <> EM43:Z9 THEN
            Z4 := EM45:Z9 + Z3 + 4;
            Z7 := EM0:Z4;
            Z7 := Z7 / 256;
            EM0:Z4 := Z7 * 256;
          END_IF;
          EM1.L:Z1 := EM3677:Z9;   // スロット番号
          EM0:Z1 := 7;
          // 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない
          IF EM3677:Z9 = EM39:Z9 THEN
            EM39:Z9 := EM39:Z9 + 1;
          END_IF;
        ELSE
          // デバイスタイプ別読み取り
          // ワードデバイス (EM, DM, ZF): Z8 (access_type) で幅を選ぶ
          //   2=.L(32bit符号付き)
          //   1=.U(16bit符号なし)
          //   3=.D(32bit符号なし)
          //   4=.F(実数)
          //   それ以外=.S(16bit符号付き/既定)
          // ビットデバイス (R, MR, B, LR): ON→true, OFF→false
          //   整数の 1/0 ではなく真偽値。0 は Ruby では真なので、
          //   整数にすると if $MR10 が常に成立してしまう
          IF Z5 = 0 THEN
            IF Z8 = 2 THEN
              EM1.L:Z1 := EM0.L:Z6;
              EM0:Z1 := 4;
            ELSIF Z8 = 1 THEN
              EM1.L:Z1 := EM0.U:Z6;
              EM0:Z1 := 4;
            ELSIF Z8 = 3 THEN
              EM1.L:Z1 := EM0.D:Z6;
              EM0:Z1 := 4;
            ELSIF Z8 = 4 THEN
              EM1.F:Z1 := EM0.F:Z6;
              EM0:Z1 := 5;
            ELSE
              EM1.L:Z1 := EM0.S:Z6;
              EM0:Z1 := 4;
            END_IF;
          ELSIF Z5 = 1 THEN
            IF Z8 = 2 THEN
              EM1.L:Z1 := DM0.L:Z6;
              EM0:Z1 := 4;
            ELSIF Z8 = 1 THEN
              EM1.L:Z1 := DM0.U:Z6;
              EM0:Z1 := 4;
            ELSIF Z8 = 3 THEN
              EM1.L:Z1 := DM0.D:Z6;
              EM0:Z1 := 4;
            ELSIF Z8 = 4 THEN
              EM1.F:Z1 := DM0.F:Z6;
              EM0:Z1 := 5;
            ELSE
              EM1.L:Z1 := DM0.S:Z6;
              EM0:Z1 := 4;
            END_IF;
          ELSIF Z5 = 2 THEN
            IF Z8 = 2 THEN
              EM1.L:Z1 := ZF0.L:Z6;
              EM0:Z1 := 4;
            ELSIF Z8 = 1 THEN
              EM1.L:Z1 := ZF0.U:Z6;
              EM0:Z1 := 4;
            ELSIF Z8 = 3 THEN
              EM1.L:Z1 := ZF0.D:Z6;
              EM0:Z1 := 4;
            ELSIF Z8 = 4 THEN
              EM1.F:Z1 := ZF0.F:Z6;
              EM0:Z1 := 5;
            ELSE
              EM1.L:Z1 := ZF0.S:Z6;
              EM0:Z1 := 4;
            END_IF;
          ELSIF Z5 = 3 THEN
            IF Z8 = 5 THEN
              IF R0:Z6 THEN
                EM1.L:Z1 := 1;
                EM0:Z1 := 3;
              ELSE
                EM1.L:Z1 := 0;
                EM0:Z1 := 2;
              END_IF;
            ELSE
              IF Z8 = 2 THEN
                EM1.L:Z1 := R0.L:Z6;
                EM0:Z1 := 4;
              ELSIF Z8 = 1 THEN
                EM1.L:Z1 := R0.U:Z6;
                EM0:Z1 := 4;
              ELSIF Z8 = 3 THEN
                EM1.L:Z1 := R0.D:Z6;
                EM0:Z1 := 4;
              ELSIF Z8 = 4 THEN
                EM1.F:Z1 := R0.F:Z6;
                EM0:Z1 := 5;
              ELSE
                EM1.L:Z1 := R0.S:Z6;
                EM0:Z1 := 4;
              END_IF;
            END_IF;
          ELSIF Z5 = 4 THEN
            IF Z8 = 5 THEN
              IF MR0:Z6 THEN
                EM1.L:Z1 := 1;
                EM0:Z1 := 3;
              ELSE
                EM1.L:Z1 := 0;
                EM0:Z1 := 2;
              END_IF;
            ELSE
              IF Z8 = 2 THEN
                EM1.L:Z1 := MR0.L:Z6;
                EM0:Z1 := 4;
              ELSIF Z8 = 1 THEN
                EM1.L:Z1 := MR0.U:Z6;
                EM0:Z1 := 4;
              ELSIF Z8 = 3 THEN
                EM1.L:Z1 := MR0.D:Z6;
                EM0:Z1 := 4;
              ELSIF Z8 = 4 THEN
                EM1.F:Z1 := MR0.F:Z6;
                EM0:Z1 := 5;
              ELSE
                EM1.L:Z1 := MR0.S:Z6;
                EM0:Z1 := 4;
              END_IF;
            END_IF;
          ELSIF Z5 = 5 THEN
            IF Z8 = 5 THEN
              IF B0:Z6 THEN
                EM1.L:Z1 := 1;
                EM0:Z1 := 3;
              ELSE
                EM1.L:Z1 := 0;
                EM0:Z1 := 2;
              END_IF;
            ELSE
              IF Z8 = 2 THEN
                EM1.L:Z1 := B0.L:Z6;
                EM0:Z1 := 4;
              ELSIF Z8 = 1 THEN
                EM1.L:Z1 := B0.U:Z6;
                EM0:Z1 := 4;
              ELSIF Z8 = 3 THEN
                EM1.L:Z1 := B0.D:Z6;
                EM0:Z1 := 4;
              ELSIF Z8 = 4 THEN
                EM1.F:Z1 := B0.F:Z6;
                EM0:Z1 := 5;
              ELSE
                EM1.L:Z1 := B0.S:Z6;
                EM0:Z1 := 4;
              END_IF;
            END_IF;
          ELSIF Z5 = 6 THEN
            IF Z8 = 5 THEN
              IF LR0:Z6 THEN
                EM1.L:Z1 := 1;
                EM0:Z1 := 3;
              ELSE
                EM1.L:Z1 := 0;
                EM0:Z1 := 2;
              END_IF;
            ELSE
              IF Z8 = 2 THEN
                EM1.L:Z1 := LR0.L:Z6;
                EM0:Z1 := 4;
              ELSIF Z8 = 1 THEN
                EM1.L:Z1 := LR0.U:Z6;
                EM0:Z1 := 4;
              ELSIF Z8 = 3 THEN
                EM1.L:Z1 := LR0.D:Z6;
                EM0:Z1 := 4;
              ELSIF Z8 = 4 THEN
                EM1.F:Z1 := LR0.F:Z6;
                EM0:Z1 := 5;
              ELSE
                EM1.L:Z1 := LR0.S:Z6;
                EM0:Z1 := 4;
              END_IF;
            END_IF;
          ELSE
            EM1:Z9 := 3;
            EM2:Z9 := 2;
            EXIT;
          END_IF;
        END_IF;
      ELSIF EM0:Z1 = 8 THEN
        // スロットの見出し。R[a] を書き換える前に読む
        Z4 := EM1.L:Z1;
        Z4 := Z4 * 52 + 2012 + Z9;
        EM18.L:Z9 := EM0:Z4;   // 要素数
        // 負の添字は後ろから数える (Ruby の a[-1] は最後の要素)
        EM16.L:Z9 := EM1.L:Z2;
        IF EM16.L:Z9 < 0 THEN
          EM16.L:Z9 := EM16.L:Z9 + EM18.L:Z9;
        END_IF;
        // 範囲外は nil (Ruby と同じ)。エラーにはしない
        IF EM16.L:Z9 < 0 THEN
          EM1.L:Z1 := 0;
          EM0:Z1 := 1;
        ELSIF EM16.L:Z9 >= EM18.L:Z9 THEN
          EM1.L:Z1 := 0;
          EM0:Z1 := 1;
        ELSE
          Z5 := EM16.L:Z9;
          Z5 := Z5 * 4 + Z4 + 4;
          EM1.L:Z1 := EM1.L:Z5;
          EM0:Z1 := EM0:Z5;
        END_IF;
      ELSIF EM0:Z1 = 9 THEN
        // 鍵の配列の見出し。R[a] を書き換える前に読む
        Z4 := EM1:Z1;
        Z4 := Z4 * 52 + 2012 + Z9;
        EM18.L:Z9 := EM0:Z4;   // 組の数
        Z5 := EM2:Z1;   // 値の配列
        Z5 := Z5 * 52 + 2012 + Z9;
        // 鍵を先頭から探す。一致は型と値の両方 (Ruby の eql? と同じ)
        EM16.L:Z9 := -1;
        IF EM18.L:Z9 > 0 THEN
          Z8 := EM18.L:Z9;
          Z8 := Z8 - 1;
          FOR Z6 := 0 TO Z8 DO
            IF EM16.L:Z9 < 0 THEN
              // 最初に一致したものを採る
              Z7 := Z6 * 4 + Z4 + 4;
              IF EM0:Z7 = EM0:Z2 THEN
                IF EM0:Z2 = 7 THEN
                  // 文字列の鍵は中身で照合する。スロットが違っても同じ鍵
                  // 文字列は中身で比べる。スロット番号ではない
                  // Z3 を借りる。返すまでの間に呼ぶ側の値を壊さないため
                  EM46:Z9 := Z3;
                  EM43:Z9 := 0;
                  Z3 := EM1.L:Z7;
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
                        Z3 := EM1.L:Z7;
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
                    EM16.L:Z9 := Z6;
                  END_IF;
                ELSE
                  IF EM1.L:Z7 = EM1.L:Z2 THEN
                    EM16.L:Z9 := Z6;
                  END_IF;
                END_IF;
              END_IF;
            END_IF;
          END_FOR;
        END_IF;
        IF EM16.L:Z9 < 0 THEN
          // 無い鍵は nil (Ruby と同じ)
          EM1.L:Z1 := 0;
          EM0:Z1 := 1;
        ELSE
          Z7 := EM16.L:Z9;
          Z7 := Z7 * 4 + Z5 + 4;
          EM1.L:Z1 := EM1.L:Z7;
          EM0:Z1 := EM0:Z7;
        END_IF;
      ELSIF EM0:Z1 = 7 THEN
        Z4 := EM1.L:Z1;
        Z4 := Z4 * 52 + 2012 + Z9;
        EM16.L:Z9 := EM1.L:Z2;
        IF EM16.L:Z9 < 0 THEN
          // 負の添字は後ろから数える。文字数が要るので一度なめる
          EM49:Z9 := 65535;
          // 文字の切れ目を先頭から数える。バイト列は 1 回だけなめる
          EM45:Z9 := EM0:Z4;   // バイト数
          EM47:Z9 := 0;
          EM48:Z9 := 0;
          EM50:Z9 := EM45:Z9;   // 見つからなければバイト数のまま
          EM51:Z9 := EM45:Z9;
          IF EM45:Z9 > 0 THEN
            Z6 := EM45:Z9;
            Z6 := Z6 - 1;
            FOR EM42:Z9 := 0 TO Z6 DO
              Z8 := EM42:Z9 / 2;
              Z7 := Z8 + Z4 + 4;
              Z7 := EM0:Z7;
              Z8 := Z7 / 256;
              Z7 := Z7 - Z8 * 256;
              IF EM42:Z9 - (EM42:Z9 / 2) * 2 = 0 THEN
                Z7 := Z8;   // 偶数の位置は上位バイト
              END_IF;
              // この位置が文字の先頭かどうか
              EM43:Z9 := 1;
              IF EM40:Z9 = 0 THEN
                // 継続バイト (10xxxxxx) は文字の途中
                IF (Z7 >= 128) AND (Z7 < 192) THEN
                  EM43:Z9 := 0;
                END_IF;
              ELSIF EM40:Z9 = 1 THEN
                IF EM48:Z9 = 1 THEN
                  // 先導バイトの次は後続バイト
                  EM43:Z9 := 0;
                  EM48:Z9 := 0;
                ELSE
                  // 先導バイト (0x81-0x9F, 0xE0-0xEF) なら次のバイトは後続
                  IF (Z7 >= 129) AND (Z7 <= 159) THEN
                    EM48:Z9 := 1;
                  END_IF;
                  IF (Z7 >= 224) AND (Z7 <= 239) THEN
                    EM48:Z9 := 1;
                  END_IF;
                END_IF;
              END_IF;
              // ASCII はどのバイトも文字の先頭なので何も見ない
              IF EM43:Z9 = 1 THEN
                IF EM49:Z9 <= 96 THEN
                  // 探している文字なら位置を控える。次の切れ目がその文字の終わり
                  IF EM47:Z9 = EM49:Z9 THEN
                    EM50:Z9 := EM42:Z9;
                  END_IF;
                  Z7 := EM49:Z9 + 1;
                  IF EM47:Z9 = Z7 THEN
                    EM51:Z9 := EM42:Z9;
                  END_IF;
                END_IF;
                EM47:Z9 := EM47:Z9 + 1;
              END_IF;
            END_FOR;
          END_IF;
          EM16.L:Z9 := EM16.L:Z9 + EM47:Z9;
        END_IF;
        IF EM16.L:Z9 < 0 THEN
          // 後ろから数えても先頭より前。範囲外は nil (Ruby と同じ)
          EM1.L:Z1 := 0;
          EM0:Z1 := 1;
        ELSIF EM16.L:Z9 > 96 THEN
          // 1 文字 1 バイト以上なので、バイト数を超える番号は必ず範囲外
          EM1.L:Z1 := 0;
          EM0:Z1 := 1;
        ELSE
          EM49:Z9 := EM16.L:Z9;
          // 文字の切れ目を先頭から数える。バイト列は 1 回だけなめる
          EM45:Z9 := EM0:Z4;   // バイト数
          EM47:Z9 := 0;
          EM48:Z9 := 0;
          EM50:Z9 := EM45:Z9;   // 見つからなければバイト数のまま
          EM51:Z9 := EM45:Z9;
          IF EM45:Z9 > 0 THEN
            Z6 := EM45:Z9;
            Z6 := Z6 - 1;
            FOR EM42:Z9 := 0 TO Z6 DO
              Z8 := EM42:Z9 / 2;
              Z7 := Z8 + Z4 + 4;
              Z7 := EM0:Z7;
              Z8 := Z7 / 256;
              Z7 := Z7 - Z8 * 256;
              IF EM42:Z9 - (EM42:Z9 / 2) * 2 = 0 THEN
                Z7 := Z8;   // 偶数の位置は上位バイト
              END_IF;
              // この位置が文字の先頭かどうか
              EM43:Z9 := 1;
              IF EM40:Z9 = 0 THEN
                // 継続バイト (10xxxxxx) は文字の途中
                IF (Z7 >= 128) AND (Z7 < 192) THEN
                  EM43:Z9 := 0;
                END_IF;
              ELSIF EM40:Z9 = 1 THEN
                IF EM48:Z9 = 1 THEN
                  // 先導バイトの次は後続バイト
                  EM43:Z9 := 0;
                  EM48:Z9 := 0;
                ELSE
                  // 先導バイト (0x81-0x9F, 0xE0-0xEF) なら次のバイトは後続
                  IF (Z7 >= 129) AND (Z7 <= 159) THEN
                    EM48:Z9 := 1;
                  END_IF;
                  IF (Z7 >= 224) AND (Z7 <= 239) THEN
                    EM48:Z9 := 1;
                  END_IF;
                END_IF;
              END_IF;
              // ASCII はどのバイトも文字の先頭なので何も見ない
              IF EM43:Z9 = 1 THEN
                IF EM49:Z9 <= 96 THEN
                  // 探している文字なら位置を控える。次の切れ目がその文字の終わり
                  IF EM47:Z9 = EM49:Z9 THEN
                    EM50:Z9 := EM42:Z9;
                  END_IF;
                  Z7 := EM49:Z9 + 1;
                  IF EM47:Z9 = Z7 THEN
                    EM51:Z9 := EM42:Z9;
                  END_IF;
                END_IF;
                EM47:Z9 := EM47:Z9 + 1;
              END_IF;
            END_FOR;
          END_IF;
          IF EM50:Z9 >= EM45:Z9 THEN
            // そこまで文字が無い。範囲外は nil (Ruby と同じ)
            EM1.L:Z1 := 0;
            EM0:Z1 := 1;
          ELSE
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
            Z3 := EM3677:Z9;
            Z3 := Z3 * 52 + 2012 + Z9;
            EM16.L:Z9 := 0;   // 新しいスロットは空から始める
            EM18.L:Z9 := EM51:Z9 - EM50:Z9;   // その文字のバイト数
            IF EM18.L:Z9 > 0 THEN
              Z6 := EM18.L:Z9;
              Z6 := Z6 - 1;
              FOR Z5 := 0 TO Z6 DO
                // 継ぎ足す元のバイトを 1 つ取り出す
                EM48:Z9 := EM50:Z9 + Z5;   // 元の位置
                Z7 := EM48:Z9 / 2;
                Z8 := Z7 + Z4 + 4;
                Z8 := EM0:Z8;
                Z7 := Z7 * 2;
                IF EM48:Z9 = Z7 THEN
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
            EM1.L:Z1 := EM3677:Z9;   // スロット番号
            EM0:Z1 := 7;
            // 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない
            IF EM3677:Z9 = EM39:Z9 THEN
              EM39:Z9 := EM39:Z9 + 1;
            END_IF;
          END_IF;
        END_IF;
      ELSIF EM0:Z1 = 4 THEN
        IF EM0:Z2 <> 4 THEN
          EM1:Z9 := 3;
          EM2:Z9 := 2;
          EXIT;
        END_IF;
        // 整数のビットを 1 つ取る (Ruby の Integer#[])
        IF EM1.L:Z2 < 0 THEN
          // 添字が負なら 0 (Ruby と同じ)
          EM1.L:Z1 := 0;
        ELSE
          EM18.L:Z9 := EM1.L:Z2;   // 桁数
          IF EM18.L:Z9 >= 32 THEN
            // 全部ずれる。左は 0、右は符号で埋まる
            IF EM1.L:Z1 < 0 THEN
              EM1.L:Z1 := -1;
            ELSE
              EM1.L:Z1 := 0;
            END_IF;
          ELSE
            IF EM1.L:Z1 < 0 THEN
              // 負は反転して正にしてからずらし、戻す。符号が保たれる
              EM16.L:Z9 := -(EM1.L:Z1);
              EM16.L:Z9 := EM16.L:Z9 - 1;   // ~x = -x - 1
              EM16.L:Z9 := SHR(EM16.L:Z9, EM18.L:Z9);
              EM1.L:Z1 := -(EM16.L:Z9);
              EM1.L:Z1 := EM1.L:Z1 - 1;   // ~x = -x - 1
            ELSE
              EM1.L:Z1 := SHR(EM1.L:Z1, EM18.L:Z9);
            END_IF;
          END_IF;
          EM1.L:Z1 := EM1.L:Z1 AND 1;
        END_IF;
      ELSE
        // デバイス参照・配列・ハッシュ・文字列・整数以外への添字アクセスは未対応
        EM1:Z9 := 3;
        EM2:Z9 := 2;
        EXIT;
      END_IF;

    ELSIF EM6:Z9 = 36 THEN
      // OP_SETIDX (B): R[a][R[a+1]] = R[a+2] (デバイス・配列)
      Z1 := EM0:Z9 + EM33:Z9;
      EM7:Z9 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      EM72:Z9 := 0;
      Z1 := EM7:Z9 * 4 + EM32:Z9 + Z9;
      Z2 := (EM7:Z9 + 1) * 4 + EM32:Z9 + Z9;
      Z3 := (EM7:Z9 + 2) * 4 + EM32:Z9 + Z9;
      IF EM0:Z1 = 11 THEN
        // デバイス参照から種別・幅・アドレスを取り出す
        Z8 := EM2:Z1 / 16;   // アクセス幅
        Z5 := EM2:Z1 - Z8 * 16;   // デバイス種別
        // アドレス = ベース + 添字。範囲外は黙って別の場所を読み書きしてしまうため弾く
        // **上も下も同じエラーなので 1 つの条件で見ます** (`in_range`)
        EM16.L:Z9 := EM1:Z1 + EM1.L:Z2;
        IF (EM16.L:Z9 >= 0) AND (EM16.L:Z9 <= 65535) THEN
          Z6 := EM16.L:Z9;
        ELSE
          EM1:Z9 := 3;
          EM2:Z9 := 2;
          EXIT;
        END_IF;
        IF EM0:Z3 = 7 THEN
          // 文字列を書けるのは EM / DM / ZF だけ
          // **この検査は FOR の外に置く。** 中の BREAK は FOR を抜けるだけで
          // 命令ループから出られず、エラーを書いてもそのまま走り続ける
          IF Z5 > 2 THEN
            EM1:Z9 := 3;
            EM2:Z9 := 2;
            EXIT;
          END_IF;
          // 桁数。0 なら終端付き
          Z7 := Z8 / 16;
          // 文字列スロットの見出し
          Z4 := EM1.L:Z3;
          Z4 := Z4 * 52 + 2012 + Z9;
          EM18.L:Z9 := EM0:Z4;   // バイト数
          // 書く長さと埋めるバイトを決める
          IF Z7 = 0 THEN
            // 終端付き。バイト列 + 0
            EM16.L:Z9 := EM18.L:Z9 + 1;
            Z8 := 0;
          ELSE
            // 固定長。余りは FARUBY_STR_FILL
            EM16.L:Z9 := Z7;
            Z8 := EM41:Z9;
          END_IF;
          // 中身の長さ。桁からはみ出す分は切り詰める
          IF EM18.L:Z9 > EM16.L:Z9 THEN
            EM18.L:Z9 := EM16.L:Z9;
          END_IF;
          // ワード数。奇数バイトなら最後のワードの下位バイトは埋めるバイト
          Z2 := EM16.L:Z9 + 1;
          Z2 := Z2 / 2;
          IF Z2 > 0 THEN
            Z2 := Z2 - 1;
            FOR Z3 := 0 TO Z2 DO
              Z1 := Z3 * 2;   // 先頭バイトの位置
              Z7 := Z1 + 1;
              IF Z7 < EM18.L:Z9 THEN
                // 2 バイトとも中身。並びが同じなのでそのまま写す
                Z7 := Z3 + Z4 + 4;
                Z7 := EM0:Z7;
              ELSE
                // 末尾の半端なワード。バイトごとに決める
                Z7 := 0;
                IF Z1 < EM18.L:Z9 THEN
                  Z7 := Z3 + Z4 + 4;
                  Z7 := EM0:Z7;
                  // 上位バイトだけ中身
                  Z7 := Z7 / 256;
                ELSE
                  IF Z1 < EM16.L:Z9 THEN
                    Z7 := Z8;
                  END_IF;
                END_IF;
                Z7 := Z7 * 256;
                Z1 := Z1 + 1;
                IF Z1 < EM16.L:Z9 THEN
                  Z7 := Z7 + Z8;
                END_IF;
              END_IF;
              // ワードデバイスへ 1 ワード。種別は FOR に入る前に検査済み
              Z1 := Z3 + Z6;
              IF Z5 = 0 THEN
                EM0.U:Z1 := Z7;
              ELSIF Z5 = 1 THEN
                DM0.U:Z1 := Z7;
              ELSE
                ZF0.U:Z1 := Z7;
              END_IF;
            END_FOR;
          END_IF;
        ELSIF EM0:Z3 = 8 THEN
          // **検査はすべて FOR の外に置く。** 中の BREAK は FOR を抜けるだけで
          // 命令ループから出られず、エラーを書いてもそのまま走り続ける
          // 個別ビットには書けない。1 要素が何ビットか決まらない
          IF Z8 = 5 THEN
            EM1:Z9 := 3;
            EM2:Z9 := 2;
            EXIT;
          END_IF;
          // 生成コードが知っている種別か。知らない種別は FOR に入る前に弾く
          EM47:Z9 := 0;
          IF Z5 = 0 THEN
            EM47:Z9 := 1;
          END_IF;
          IF Z5 = 1 THEN
            EM47:Z9 := 1;
          END_IF;
          IF Z5 = 2 THEN
            EM47:Z9 := 1;
          END_IF;
          IF Z5 = 3 THEN
            EM47:Z9 := 1;
          END_IF;
          IF Z5 = 4 THEN
            EM47:Z9 := 1;
          END_IF;
          IF Z5 = 5 THEN
            EM47:Z9 := 1;
          END_IF;
          IF Z5 = 6 THEN
            EM47:Z9 := 1;
          END_IF;
          IF EM47:Z9 = 0 THEN
            EM1:Z9 := 3;
            EM2:Z9 := 2;
            EXIT;
          END_IF;
          // 刻み。幅のワード数、ビットデバイスならその 16 倍
          EM45:Z9 := 1;
          IF Z8 = 2 THEN
            EM45:Z9 := 2;
          END_IF;
          IF Z8 = 3 THEN
            EM45:Z9 := 2;
          END_IF;
          IF Z8 = 4 THEN
            EM45:Z9 := 2;
          END_IF;
          IF Z5 > 2 THEN
            EM45:Z9 := EM45:Z9 * 16;
          END_IF;
          // スロットの見出しと書き先の先頭。どちらもループの中で動かさない
          Z4 := EM1.L:Z3;
          Z4 := Z4 * 52 + 2012 + Z9;
          EM44:Z9 := Z6;   // 書き先の先頭
          EM18.L:Z9 := EM0:Z4;   // 要素数
          // 数値でない要素があった印。FOR を出てから判定する
          EM43:Z9 := 0;
          IF EM18.L:Z9 > 0 THEN
            Z7 := EM18.L:Z9;
            Z7 := Z7 - 1;
            FOR EM42:Z9 := 0 TO Z7 DO
              Z3 := EM42:Z9 * 4 + Z4 + 4;
              EM47:Z9 := 0;
              IF (EM0:Z3 >= 4) AND (EM0:Z3 <= 5) THEN
                EM47:Z9 := 1;
              END_IF;
              IF EM47:Z9 = 0 THEN
                EM43:Z9 := 1;
              ELSE
                Z6 := EM42:Z9 * EM45:Z9 + EM44:Z9;
                // レジスタの値を書き込み先の幅に合わせて変換する
                // 使う側の形だけを作る。Infinity や NaN の整数変換は
                // 浮動小数点フォーマット異常になるため、.F 書き込みでは行わない
                IF Z8 = 4 THEN
                  IF EM0:Z3 = 5 THEN
                    EM18.F:Z9 := EM1.F:Z3;
                  ELSE
                    EM18.F:Z9 := EM1.L:Z3;   // 整数→実数
                  END_IF;
                ELSE
                  IF EM0:Z3 = 5 THEN
                    EM16.L:Z9 := EM1.F:Z3;   // 実数→整数 (0方向へ切り捨て)
                    // この機種の実数→整数は四捨五入。0 方向へ 1 だけ戻す
                    IF EM1.F:Z3 >= 0 THEN
                      IF EM16.L:Z9 > EM1.F:Z3 THEN
                        EM16.L:Z9 := EM16.L:Z9 - 1;
                      END_IF;
                    ELSE
                      IF EM16.L:Z9 < EM1.F:Z3 THEN
                        EM16.L:Z9 := EM16.L:Z9 + 1;
                      END_IF;
                    END_IF;
                  ELSE
                    EM16.L:Z9 := EM1.L:Z3;
                  END_IF;
                END_IF;
                // デバイスタイプ別書き込み
                // ワードデバイス (EM, DM, ZF): Z8 (access_type) で幅を選ぶ
                //   2=.L(32bit符号付き)
                //   1=.U(16bit符号なし)
                //   3=.D(32bit符号なし)
                //   4=.F(実数)
                //   それ以外=.S(16bit符号付き/既定)
                // ビットデバイス (R, MR, B, LR): 非0→ON, 0→OFF
                //   true=1 / false=nil=0 なので値だけで判定できる
                IF Z5 = 0 THEN
                  IF Z8 = 2 THEN
                    EM0.L:Z6 := EM16.L:Z9;
                  ELSIF Z8 = 1 THEN
                    EM0.U:Z6 := EM16.L:Z9;
                  ELSIF Z8 = 3 THEN
                    EM0.D:Z6 := EM16.L:Z9;
                  ELSIF Z8 = 4 THEN
                    EM0.F:Z6 := EM18.F:Z9;
                  ELSE
                    EM0.S:Z6 := EM16.L:Z9;
                  END_IF;
                ELSIF Z5 = 1 THEN
                  IF Z8 = 2 THEN
                    DM0.L:Z6 := EM16.L:Z9;
                  ELSIF Z8 = 1 THEN
                    DM0.U:Z6 := EM16.L:Z9;
                  ELSIF Z8 = 3 THEN
                    DM0.D:Z6 := EM16.L:Z9;
                  ELSIF Z8 = 4 THEN
                    DM0.F:Z6 := EM18.F:Z9;
                  ELSE
                    DM0.S:Z6 := EM16.L:Z9;
                  END_IF;
                ELSIF Z5 = 2 THEN
                  IF Z8 = 2 THEN
                    ZF0.L:Z6 := EM16.L:Z9;
                  ELSIF Z8 = 1 THEN
                    ZF0.U:Z6 := EM16.L:Z9;
                  ELSIF Z8 = 3 THEN
                    ZF0.D:Z6 := EM16.L:Z9;
                  ELSIF Z8 = 4 THEN
                    ZF0.F:Z6 := EM18.F:Z9;
                  ELSE
                    ZF0.S:Z6 := EM16.L:Z9;
                  END_IF;
                ELSIF Z5 = 3 THEN
                  IF Z8 = 5 THEN
                    IF EM16.L:Z9 <> 0 THEN
                      R0:Z6 := TRUE;
                    ELSE
                      R0:Z6 := FALSE;
                    END_IF;
                  ELSE
                    IF Z8 = 2 THEN
                      R0.L:Z6 := EM16.L:Z9;
                    ELSIF Z8 = 1 THEN
                      R0.U:Z6 := EM16.L:Z9;
                    ELSIF Z8 = 3 THEN
                      R0.D:Z6 := EM16.L:Z9;
                    ELSIF Z8 = 4 THEN
                      R0.F:Z6 := EM18.F:Z9;
                    ELSE
                      R0.S:Z6 := EM16.L:Z9;
                    END_IF;
                  END_IF;
                ELSIF Z5 = 4 THEN
                  IF Z8 = 5 THEN
                    IF EM16.L:Z9 <> 0 THEN
                      MR0:Z6 := TRUE;
                    ELSE
                      MR0:Z6 := FALSE;
                    END_IF;
                  ELSE
                    IF Z8 = 2 THEN
                      MR0.L:Z6 := EM16.L:Z9;
                    ELSIF Z8 = 1 THEN
                      MR0.U:Z6 := EM16.L:Z9;
                    ELSIF Z8 = 3 THEN
                      MR0.D:Z6 := EM16.L:Z9;
                    ELSIF Z8 = 4 THEN
                      MR0.F:Z6 := EM18.F:Z9;
                    ELSE
                      MR0.S:Z6 := EM16.L:Z9;
                    END_IF;
                  END_IF;
                ELSIF Z5 = 5 THEN
                  IF Z8 = 5 THEN
                    IF EM16.L:Z9 <> 0 THEN
                      B0:Z6 := TRUE;
                    ELSE
                      B0:Z6 := FALSE;
                    END_IF;
                  ELSE
                    IF Z8 = 2 THEN
                      B0.L:Z6 := EM16.L:Z9;
                    ELSIF Z8 = 1 THEN
                      B0.U:Z6 := EM16.L:Z9;
                    ELSIF Z8 = 3 THEN
                      B0.D:Z6 := EM16.L:Z9;
                    ELSIF Z8 = 4 THEN
                      B0.F:Z6 := EM18.F:Z9;
                    ELSE
                      B0.S:Z6 := EM16.L:Z9;
                    END_IF;
                  END_IF;
                ELSIF Z5 = 6 THEN
                  IF Z8 = 5 THEN
                    IF EM16.L:Z9 <> 0 THEN
                      LR0:Z6 := TRUE;
                    ELSE
                      LR0:Z6 := FALSE;
                    END_IF;
                  ELSE
                    IF Z8 = 2 THEN
                      LR0.L:Z6 := EM16.L:Z9;
                    ELSIF Z8 = 1 THEN
                      LR0.U:Z6 := EM16.L:Z9;
                    ELSIF Z8 = 3 THEN
                      LR0.D:Z6 := EM16.L:Z9;
                    ELSIF Z8 = 4 THEN
                      LR0.F:Z6 := EM18.F:Z9;
                    ELSE
                      LR0.S:Z6 := EM16.L:Z9;
                    END_IF;
                  END_IF;
                ELSE
                  // 呼ぶ側が種別を確かめている。ここへは来ない
                END_IF;
              END_IF;
            END_FOR;
          END_IF;
          IF EM43:Z9 = 1 THEN
            // 数値でない要素があった。入れ子の書き出し方は決めていない
            EM1:Z9 := 3;
            EM2:Z9 := 2;
            EXIT;
          END_IF;
        ELSIF EM0:Z3 = 9 THEN
          // ハッシュはデバイスへ写せない。鍵の並べ方が決まらない
          EM1:Z9 := 3;
          EM2:Z9 := 2;
          EXIT;
        ELSIF Z8 >= 6 THEN
          // 文字列の桁 (T) に文字列以外を書こうとした
          EM1:Z9 := 3;
          EM2:Z9 := 2;
          EXIT;
        ELSE
          // レジスタの値を書き込み先の幅に合わせて変換する
          // 使う側の形だけを作る。Infinity や NaN の整数変換は
          // 浮動小数点フォーマット異常になるため、.F 書き込みでは行わない
          IF Z8 = 4 THEN
            IF EM0:Z3 = 5 THEN
              EM18.F:Z9 := EM1.F:Z3;
            ELSE
              EM18.F:Z9 := EM1.L:Z3;   // 整数→実数
            END_IF;
          ELSE
            IF EM0:Z3 = 5 THEN
              EM16.L:Z9 := EM1.F:Z3;   // 実数→整数 (0方向へ切り捨て)
              // この機種の実数→整数は四捨五入。0 方向へ 1 だけ戻す
              IF EM1.F:Z3 >= 0 THEN
                IF EM16.L:Z9 > EM1.F:Z3 THEN
                  EM16.L:Z9 := EM16.L:Z9 - 1;
                END_IF;
              ELSE
                IF EM16.L:Z9 < EM1.F:Z3 THEN
                  EM16.L:Z9 := EM16.L:Z9 + 1;
                END_IF;
              END_IF;
            ELSE
              EM16.L:Z9 := EM1.L:Z3;
            END_IF;
          END_IF;
          // デバイスタイプ別書き込み
          // ワードデバイス (EM, DM, ZF): Z8 (access_type) で幅を選ぶ
          //   2=.L(32bit符号付き)
          //   1=.U(16bit符号なし)
          //   3=.D(32bit符号なし)
          //   4=.F(実数)
          //   それ以外=.S(16bit符号付き/既定)
          // ビットデバイス (R, MR, B, LR): 非0→ON, 0→OFF
          //   true=1 / false=nil=0 なので値だけで判定できる
          IF Z5 = 0 THEN
            IF Z8 = 2 THEN
              EM0.L:Z6 := EM16.L:Z9;
            ELSIF Z8 = 1 THEN
              EM0.U:Z6 := EM16.L:Z9;
            ELSIF Z8 = 3 THEN
              EM0.D:Z6 := EM16.L:Z9;
            ELSIF Z8 = 4 THEN
              EM0.F:Z6 := EM18.F:Z9;
            ELSE
              EM0.S:Z6 := EM16.L:Z9;
            END_IF;
          ELSIF Z5 = 1 THEN
            IF Z8 = 2 THEN
              DM0.L:Z6 := EM16.L:Z9;
            ELSIF Z8 = 1 THEN
              DM0.U:Z6 := EM16.L:Z9;
            ELSIF Z8 = 3 THEN
              DM0.D:Z6 := EM16.L:Z9;
            ELSIF Z8 = 4 THEN
              DM0.F:Z6 := EM18.F:Z9;
            ELSE
              DM0.S:Z6 := EM16.L:Z9;
            END_IF;
          ELSIF Z5 = 2 THEN
            IF Z8 = 2 THEN
              ZF0.L:Z6 := EM16.L:Z9;
            ELSIF Z8 = 1 THEN
              ZF0.U:Z6 := EM16.L:Z9;
            ELSIF Z8 = 3 THEN
              ZF0.D:Z6 := EM16.L:Z9;
            ELSIF Z8 = 4 THEN
              ZF0.F:Z6 := EM18.F:Z9;
            ELSE
              ZF0.S:Z6 := EM16.L:Z9;
            END_IF;
          ELSIF Z5 = 3 THEN
            IF Z8 = 5 THEN
              IF EM16.L:Z9 <> 0 THEN
                R0:Z6 := TRUE;
              ELSE
                R0:Z6 := FALSE;
              END_IF;
            ELSE
              IF Z8 = 2 THEN
                R0.L:Z6 := EM16.L:Z9;
              ELSIF Z8 = 1 THEN
                R0.U:Z6 := EM16.L:Z9;
              ELSIF Z8 = 3 THEN
                R0.D:Z6 := EM16.L:Z9;
              ELSIF Z8 = 4 THEN
                R0.F:Z6 := EM18.F:Z9;
              ELSE
                R0.S:Z6 := EM16.L:Z9;
              END_IF;
            END_IF;
          ELSIF Z5 = 4 THEN
            IF Z8 = 5 THEN
              IF EM16.L:Z9 <> 0 THEN
                MR0:Z6 := TRUE;
              ELSE
                MR0:Z6 := FALSE;
              END_IF;
            ELSE
              IF Z8 = 2 THEN
                MR0.L:Z6 := EM16.L:Z9;
              ELSIF Z8 = 1 THEN
                MR0.U:Z6 := EM16.L:Z9;
              ELSIF Z8 = 3 THEN
                MR0.D:Z6 := EM16.L:Z9;
              ELSIF Z8 = 4 THEN
                MR0.F:Z6 := EM18.F:Z9;
              ELSE
                MR0.S:Z6 := EM16.L:Z9;
              END_IF;
            END_IF;
          ELSIF Z5 = 5 THEN
            IF Z8 = 5 THEN
              IF EM16.L:Z9 <> 0 THEN
                B0:Z6 := TRUE;
              ELSE
                B0:Z6 := FALSE;
              END_IF;
            ELSE
              IF Z8 = 2 THEN
                B0.L:Z6 := EM16.L:Z9;
              ELSIF Z8 = 1 THEN
                B0.U:Z6 := EM16.L:Z9;
              ELSIF Z8 = 3 THEN
                B0.D:Z6 := EM16.L:Z9;
              ELSIF Z8 = 4 THEN
                B0.F:Z6 := EM18.F:Z9;
              ELSE
                B0.S:Z6 := EM16.L:Z9;
              END_IF;
            END_IF;
          ELSIF Z5 = 6 THEN
            IF Z8 = 5 THEN
              IF EM16.L:Z9 <> 0 THEN
                LR0:Z6 := TRUE;
              ELSE
                LR0:Z6 := FALSE;
              END_IF;
            ELSE
              IF Z8 = 2 THEN
                LR0.L:Z6 := EM16.L:Z9;
              ELSIF Z8 = 1 THEN
                LR0.U:Z6 := EM16.L:Z9;
              ELSIF Z8 = 3 THEN
                LR0.D:Z6 := EM16.L:Z9;
              ELSIF Z8 = 4 THEN
                LR0.F:Z6 := EM18.F:Z9;
              ELSE
                LR0.S:Z6 := EM16.L:Z9;
              END_IF;
            END_IF;
          ELSE
            EM1:Z9 := 3;
            EM2:Z9 := 2;
            EXIT;
          END_IF;
        END_IF;
      ELSIF EM0:Z1 = 8 THEN
        // スロットの見出し。R[a] を書き換える前に読む
        Z4 := EM1.L:Z1;
        Z4 := Z4 * 52 + 2012 + Z9;
        EM18.L:Z9 := EM0:Z4;   // 要素数
        // 負の添字は後ろから数える (Ruby の a[-1] は最後の要素)
        EM16.L:Z9 := EM1.L:Z2;
        IF EM16.L:Z9 < 0 THEN
          EM16.L:Z9 := EM16.L:Z9 + EM18.L:Z9;
        END_IF;
        IF EM16.L:Z9 < 0 THEN
          // 後ろから数えても先頭より前 (Ruby は IndexError)
          EM1:Z9 := 3;
          EM2:Z9 := 2;
          EXIT;
        END_IF;
        IF EM16.L:Z9 >= 12 THEN
          // 1 スロットの容量を超える位置
          EM1:Z9 := 3;
          EM2:Z9 := 10;
          EXIT;
        END_IF;
        // 要素数を超える位置への代入は、間を nil で埋めて伸ばす
        IF EM16.L:Z9 > EM18.L:Z9 THEN
          Z6 := EM18.L:Z9;   // 埋め始め (今の要素数)
          Z7 := EM16.L:Z9;
          Z7 := Z7 - 1;   // 埋め終わり。ここは添字 > 要素数 >= 0 なので 0 未満にならない
          FOR Z8 := Z6 TO Z7 DO
            Z5 := Z8 * 4 + Z4 + 4;
            EM1.L:Z5 := 0;
            EM0:Z5 := 1;
          END_FOR;
        END_IF;
        IF EM16.L:Z9 >= EM18.L:Z9 THEN
          Z6 := EM16.L:Z9;
          EM0:Z4 := Z6 + 1;   // 要素数を伸ばす
        END_IF;
        Z5 := EM16.L:Z9;
        Z5 := Z5 * 4 + Z4 + 4;
        EM1.L:Z5 := EM1.L:Z3;
        EM0:Z5 := EM0:Z3;
      ELSIF EM0:Z1 = 9 THEN
        // 鍵の配列の見出し。R[a] を書き換える前に読む
        Z4 := EM1:Z1;
        Z4 := Z4 * 52 + 2012 + Z9;
        EM18.L:Z9 := EM0:Z4;   // 組の数
        Z5 := EM2:Z1;   // 値の配列
        Z5 := Z5 * 52 + 2012 + Z9;
        // 鍵を先頭から探す。一致は型と値の両方 (Ruby の eql? と同じ)
        EM16.L:Z9 := -1;
        IF EM18.L:Z9 > 0 THEN
          Z8 := EM18.L:Z9;
          Z8 := Z8 - 1;
          FOR Z6 := 0 TO Z8 DO
            IF EM16.L:Z9 < 0 THEN
              // 最初に一致したものを採る
              Z7 := Z6 * 4 + Z4 + 4;
              IF EM0:Z7 = EM0:Z2 THEN
                IF EM0:Z2 = 7 THEN
                  // 文字列の鍵は中身で照合する。スロットが違っても同じ鍵
                  // 文字列は中身で比べる。スロット番号ではない
                  // Z3 を借りる。返すまでの間に呼ぶ側の値を壊さないため
                  EM46:Z9 := Z3;
                  EM43:Z9 := 0;
                  Z3 := EM1.L:Z7;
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
                        Z3 := EM1.L:Z7;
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
                    EM16.L:Z9 := Z6;
                  END_IF;
                ELSE
                  IF EM1.L:Z7 = EM1.L:Z2 THEN
                    EM16.L:Z9 := Z6;
                  END_IF;
                END_IF;
              END_IF;
            END_IF;
          END_FOR;
        END_IF;
        IF EM16.L:Z9 >= 0 THEN
          // 既にある鍵は値だけ差し替える
          Z7 := EM16.L:Z9;
          Z7 := Z7 * 4 + Z5 + 4;
          EM1.L:Z7 := EM1.L:Z3;
          EM0:Z7 := EM0:Z3;
        ELSE
          // 新しい鍵は鍵と値の両方の末尾に足す
          IF EM18.L:Z9 >= 12 THEN
            // 1 スロットの容量がいっぱい
            EM1:Z9 := 3;
            EM2:Z9 := 10;
            EXIT;
          END_IF;
          EM16.L:Z9 := EM18.L:Z9;
          Z7 := EM16.L:Z9;
          Z7 := Z7 * 4 + Z4 + 4;
          EM1.L:Z7 := EM1.L:Z2;
          EM0:Z7 := EM0:Z2;
          Z7 := EM16.L:Z9;
          Z7 := Z7 * 4 + Z5 + 4;
          EM1.L:Z7 := EM1.L:Z3;
          EM0:Z7 := EM0:Z3;
          Z8 := EM18.L:Z9;
          Z8 := Z8 + 1;   // 組の数を 1 増やす
          EM0:Z4 := Z8;
          EM0:Z5 := Z8;
        END_IF;
      ELSE
        // デバイス参照・配列・ハッシュ以外への添字代入は未対応
        EM1:Z9 := 3;
        EM2:Z9 := 2;
        EXIT;
      END_IF;

    ELSIF EM6:Z9 = 37 THEN
      // OP_JMP (S): PC += signed16(a)
      // 16bit big-endian: hi byte, lo byte
      Z1 := EM0:Z9 + EM33:Z9;
      Z3 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      Z1 := EM0:Z9 + EM33:Z9;
      Z4 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      EM7:Z9 := Z3 * 256 + Z4;
      EM72:Z9 := 0;
      IF EM7:Z9 >= 32768 THEN
        EM7:Z9 := EM7:Z9 - 65536;
      END_IF;
      EM0:Z9 := EM0:Z9 + EM7:Z9;

    ELSIF EM6:Z9 = 38 THEN
      // OP_JMPIF (BS): if R[a] が真 then PC += signed16(b)
      Z1 := EM0:Z9 + EM33:Z9;
      EM7:Z9 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      // 16bit big-endian: hi byte, lo byte
      Z1 := EM0:Z9 + EM33:Z9;
      Z3 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      Z1 := EM0:Z9 + EM33:Z9;
      Z4 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      EM8:Z9 := Z3 * 256 + Z4;
      EM72:Z9 := 0;
      IF EM8:Z9 >= 32768 THEN
        EM8:Z9 := EM8:Z9 - 65536;
      END_IF;
      Z1 := EM7:Z9 * 4 + EM32:Z9 + Z9;
      IF EM0:Z1 > 2 THEN
        EM0:Z9 := EM0:Z9 + EM8:Z9;
      END_IF;

    ELSIF EM6:Z9 = 39 THEN
      // OP_JMPNOT (BS): if R[a] が偽 (nil/false) then PC += signed16(b)
      Z1 := EM0:Z9 + EM33:Z9;
      EM7:Z9 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      // 16bit big-endian: hi byte, lo byte
      Z1 := EM0:Z9 + EM33:Z9;
      Z3 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      Z1 := EM0:Z9 + EM33:Z9;
      Z4 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      EM8:Z9 := Z3 * 256 + Z4;
      EM72:Z9 := 0;
      IF EM8:Z9 >= 32768 THEN
        EM8:Z9 := EM8:Z9 - 65536;
      END_IF;
      Z1 := EM7:Z9 * 4 + EM32:Z9 + Z9;
      IF EM0:Z1 <= 2 THEN
        EM0:Z9 := EM0:Z9 + EM8:Z9;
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
