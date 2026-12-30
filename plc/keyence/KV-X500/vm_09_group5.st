// =======================================
// faRuby VM - オペコード 0x28 - 0x3C
// =======================================
// 【自動生成】このファイルを直接編集しないでください。
//   定義: tools/opcode_table.rb
//   生成: tools/kvs_generator.rb  (rake vm_core)
//   編集した場合 test_kvs_generator.rb が失敗します。
//
// ラダーでの置き場所: 内側 FOR の中 (5 番目の群)
// 並び順と役割は vm_02_prologue.st の先頭にあります。

// 担当外の番号はここで素通りする。**判定はループの外に置く。**
// 見るのは上限だけ。40 未満は手前の群が実行して
// 65535 で潰しているので、ここには届かない
IF EM54:Z9 <= 60 THEN

  // 後ろの群がもう一度実行しないように潰す。**本体より先に置く。**
  // 本体は途中で BREAK することがあり、後ろに置くと通らない
  EM54:Z9 := 65535;

  // BREAK の相手 (1 回だけ回る)。抜けるとこのスクリプトが終わる
  FOR EM20:Z9 := 1 TO 1 DO

    IF EM6:Z9 = 40 THEN
      // OP_JMPNIL (BS): if R[a] が nil then PC += signed16(b)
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
      IF EM0:Z1 = 1 THEN
        EM0:Z9 := EM0:Z9 + EM8:Z9;
      END_IF;

    ELSIF EM6:Z9 = 47 THEN
      // OP_SEND (BBB): R[a] = R[a].symbols[b](R[a+1]..)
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
      // シンボル表参照 (4ワード/エントリ)
      Z3 := EM8:Z9 * 4 + EM35:Z9;
      Z5 := ZF98304:Z3;   // メソッド番号
      Z7 := Z3 + 2;
      Z8 := ZF98304:Z7;   // 引数の数
      Z7 := Z3 + 3;
      Z4 := ZF98304:Z7;   // シンボル種別
      IF Z4 <> 2 THEN
        // メソッド名でないシンボルへの呼び出し
        EM1:Z9 := 3;
        EM2:Z9 := 3;
        EXIT;
      END_IF;
      Z3 := Z3 + 1;
      Z6 := ZF98304:Z3;   // ユーザー定義メソッドID
      Z1 := EM7:Z9 * 4 + EM32:Z9 + Z9;
      IF Z5 <> 0 THEN
        // 組み込みメソッド。フレームを積まずその場で計算する
        // new だけは引数の数を突き合わせない。クラスごとに違うので
        // initialize の OP_ENTER に任せる
        IF Z5 <> 28 THEN
          IF EM9:Z9 <> Z8 THEN
            // 引数の数が定義と違う
            // オペランドは位置引数とキーワード引数の数を4ビットずつ詰めたもの。
            // 普通の呼び出しでは引数の数と一致し、スプラットやキーワード付きは弾かれる
            EM1:Z9 := 3;
            EM2:Z9 := 3;
            EXIT;
          END_IF;
        END_IF;
        Z2 := (EM7:Z9 + 1) * 4 + EM32:Z9 + Z9;
        // メソッド番号の区分ごとにレシーバのタグの範囲を見る (METHOD_RECEIVER_GROUPS)
        // 3 未満 (!= と !) はどの型でも呼べる
        IF Z5 >= 3 THEN
          IF Z5 <= 17 THEN
            // 数値 (タグ 4-5)
            IF (EM0:Z1 < 4) OR (EM0:Z1 > 5) THEN
              EM1:Z9 := 3;
              EM2:Z9 := 4;
              EXIT;
            END_IF;
          ELSIF Z5 <= 19 THEN
            // 文字列・配列・ハッシュ (タグ 7-9)
            IF (EM0:Z1 < 7) OR (EM0:Z1 > 9) THEN
              EM1:Z9 := 3;
              EM2:Z9 := 4;
              EXIT;
            END_IF;
          ELSIF Z5 <= 20 THEN
            // 整数・文字列・配列 (タグ 4-8)
            IF (EM0:Z1 < 4) OR (EM0:Z1 > 8) THEN
              EM1:Z9 := 3;
              EM2:Z9 := 4;
              EXIT;
            END_IF;
          ELSIF Z5 <= 21 THEN
            // 配列・ハッシュ (タグ 8-9)
            IF (EM0:Z1 < 8) OR (EM0:Z1 > 9) THEN
              EM1:Z9 := 3;
              EM2:Z9 := 4;
              EXIT;
            END_IF;
          ELSIF Z5 <= 22 THEN
            // 配列 (タグ 8)
            IF EM0:Z1 <> 8 THEN
              EM1:Z9 := 3;
              EM2:Z9 := 4;
              EXIT;
            END_IF;
          ELSIF Z5 <= 25 THEN
            // ハッシュ (タグ 9)
            IF EM0:Z1 <> 9 THEN
              EM1:Z9 := 3;
              EM2:Z9 := 4;
              EXIT;
            END_IF;
          ELSIF Z5 <= 26 THEN
            // デバイス参照 (タグ 11)
            IF EM0:Z1 <> 11 THEN
              EM1:Z9 := 3;
              EM2:Z9 := 4;
              EXIT;
            END_IF;
          ELSIF Z5 <= 27 THEN
            // self (タグ 10)
            IF EM0:Z1 <> 10 THEN
              EM1:Z9 := 3;
              EM2:Z9 := 4;
              EXIT;
            END_IF;
          ELSIF Z5 <= 28 THEN
            // クラス (タグ 13-14)
            IF (EM0:Z1 < 13) OR (EM0:Z1 > 14) THEN
              EM1:Z9 := 3;
              EM2:Z9 := 4;
              EXIT;
            END_IF;
          ELSIF Z5 <= 31 THEN
            // 配列・ハッシュ (タグ 8-9)
            IF (EM0:Z1 < 8) OR (EM0:Z1 > 9) THEN
              EM1:Z9 := 3;
              EM2:Z9 := 4;
              EXIT;
            END_IF;
          ELSE
            // 文字列 (タグ 7)
            IF EM0:Z1 <> 7 THEN
              EM1:Z9 := 3;
              EM2:Z9 := 4;
              EXIT;
            END_IF;
          END_IF;
        END_IF;
        IF Z5 = 1 THEN
          // !=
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
            EM1.L:Z1 := 0;
            EM0:Z1 := 2;
          ELSE
            EM1.L:Z1 := 1;
            EM0:Z1 := 3;
          END_IF;
        ELSIF Z5 = 2 THEN
          // !
          IF EM0:Z1 > 2 THEN
            EM1.L:Z1 := 0;
            EM0:Z1 := 2;
          ELSE
            EM1.L:Z1 := 1;
            EM0:Z1 := 3;
          END_IF;
        ELSIF Z5 = 3 THEN
          // %
          // 整数どうしのみ。実数の % は未対応
          IF EM0:Z2 = 4 THEN
            IF EM0:Z1 = 4 THEN
              IF EM1.L:Z2 <> 0 THEN
                EM16.L:Z9 := EM1.L:Z1;   // 被除数を退避
                EM1.L:Z1 := EM1.L:Z1 / EM1.L:Z2;   // 0方向へ切り捨てた商
                EM18.L:Z9 := EM16.L:Z9 - EM1.L:Z1 * EM1.L:Z2;   // 余り
                IF EM18.L:Z9 <> 0 THEN
                  // 符号が違うときだけ除数を足して符号を合わせる
                  IF EM16.L:Z9 < 0 THEN
                    IF EM1.L:Z2 > 0 THEN
                      EM18.L:Z9 := EM18.L:Z9 + EM1.L:Z2;
                    END_IF;
                  ELSE
                    IF EM1.L:Z2 < 0 THEN
                      EM18.L:Z9 := EM18.L:Z9 + EM1.L:Z2;
                    END_IF;
                  END_IF;
                END_IF;
                EM1.L:Z1 := EM18.L:Z9;
                EM0:Z1 := 4;
              ELSE
                EM1:Z9 := 3;
                EM2:Z9 := 1;
                EXIT;
              END_IF;
            ELSE
              EM1:Z9 := 3;
              EM2:Z9 := 4;
              EXIT;
            END_IF;
          ELSE
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
        ELSIF Z5 = 4 THEN
          // abs
          IF EM0:Z1 = 5 THEN
            IF EM1.F:Z1 < 0 THEN
              EM1.F:Z1 := 0 - EM1.F:Z1;
            END_IF;
          ELSE
            IF EM1.L:Z1 < 0 THEN
              EM1.L:Z1 := 0 - EM1.L:Z1;
            END_IF;
          END_IF;
        ELSIF Z5 = 5 THEN
          // to_i
          IF EM0:Z1 = 5 THEN
            // 0 方向へ切り捨て (Ruby の Float#to_i と同じ)
            EM16.L:Z9 := EM1.F:Z1;
            // この機種の実数→整数は四捨五入。0 方向へ 1 だけ戻す
            IF EM1.F:Z1 >= 0 THEN
              IF EM16.L:Z9 > EM1.F:Z1 THEN
                EM16.L:Z9 := EM16.L:Z9 - 1;
              END_IF;
            ELSE
              IF EM16.L:Z9 < EM1.F:Z1 THEN
                EM16.L:Z9 := EM16.L:Z9 + 1;
              END_IF;
            END_IF;
            EM1.L:Z1 := EM16.L:Z9;
            EM0:Z1 := 4;
          END_IF;
        ELSIF Z5 = 6 THEN
          // to_f
          IF EM0:Z1 = 4 THEN
            // 整数→実数。同じスロットを .L で読んで .F で書くためスクラッチを挟む
            EM18.F:Z9 := EM1.L:Z1;
            EM1.F:Z1 := EM18.F:Z9;
            EM0:Z1 := 5;
          END_IF;
        ELSIF Z5 = 7 THEN
          // floor
          IF EM0:Z1 = 5 THEN
            // KV の実数→整数は 0 方向へ切り捨て。負で端数があるときだけ 1 引く
            EM16.L:Z9 := EM1.F:Z1;
            // この機種の実数→整数は四捨五入。0 方向へ 1 だけ戻す
            IF EM1.F:Z1 >= 0 THEN
              IF EM16.L:Z9 > EM1.F:Z1 THEN
                EM16.L:Z9 := EM16.L:Z9 - 1;
              END_IF;
            ELSE
              IF EM16.L:Z9 < EM1.F:Z1 THEN
                EM16.L:Z9 := EM16.L:Z9 + 1;
              END_IF;
            END_IF;
            IF EM1.F:Z1 < 0 THEN
              IF EM16.L:Z9 <> EM1.F:Z1 THEN
                EM16.L:Z9 := EM16.L:Z9 - 1;
              END_IF;
            END_IF;
            EM1.L:Z1 := EM16.L:Z9;
            EM0:Z1 := 4;
          END_IF;
        ELSIF Z5 = 8 THEN
          // round
          IF EM0:Z1 = 5 THEN
            // Ruby の round は 0 から遠い方へ丸める (2.5→3, -2.5→-3)
            IF EM1.F:Z1 >= 0 THEN
              EM18.F:Z9 := EM1.F:Z1 + 0.5;
            ELSE
              EM18.F:Z9 := EM1.F:Z1 - 0.5;
            END_IF;
            EM16.L:Z9 := EM18.F:Z9;
            // この機種の実数→整数は四捨五入。0 方向へ 1 だけ戻す
            IF EM18.F:Z9 >= 0 THEN
              IF EM16.L:Z9 > EM18.F:Z9 THEN
                EM16.L:Z9 := EM16.L:Z9 - 1;
              END_IF;
            ELSE
              IF EM16.L:Z9 < EM18.F:Z9 THEN
                EM16.L:Z9 := EM16.L:Z9 + 1;
              END_IF;
            END_IF;
            EM1.L:Z1 := EM16.L:Z9;
            EM0:Z1 := 4;
          END_IF;
        ELSIF Z5 = 9 THEN
          // -@
          IF EM0:Z1 = 5 THEN
            EM1.F:Z1 := 0 - EM1.F:Z1;
          ELSE
            EM1.L:Z1 := 0 - EM1.L:Z1;
          END_IF;
        ELSIF Z5 = 10 THEN
          // +@
          // +x は何もしない (Ruby と同じ)
        ELSIF Z5 = 13 THEN
          // &
          IF EM0:Z1 <> 4 THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
          IF EM0:Z2 <> 4 THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
          EM1.L:Z1 := EM1.L:Z1 AND EM1.L:Z2;
          EM0:Z1 := 4;
        ELSIF Z5 = 14 THEN
          // |
          IF EM0:Z1 <> 4 THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
          IF EM0:Z2 <> 4 THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
          EM1.L:Z1 := EM1.L:Z1 OR EM1.L:Z2;
          EM0:Z1 := 4;
        ELSIF Z5 = 15 THEN
          // ^
          IF EM0:Z1 <> 4 THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
          IF EM0:Z2 <> 4 THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
          EM1.L:Z1 := EM1.L:Z1 XOR EM1.L:Z2;
          EM0:Z1 := 4;
        ELSIF Z5 = 16 THEN
          // ~
          IF EM0:Z1 <> 4 THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
          EM1.L:Z1 := -(EM1.L:Z1);
          EM1.L:Z1 := EM1.L:Z1 - 1;   // ~x = -x - 1
        ELSIF Z5 = 17 THEN
          // >>
          IF EM0:Z1 <> 4 THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
          IF EM0:Z2 <> 4 THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
          EM18.L:Z9 := EM1.L:Z2;   // 桁数
          IF EM18.L:Z9 < 0 THEN
            // 桁数が負なら向きが逆 (Ruby と同じ)
            EM18.L:Z9 := 0 - EM18.L:Z9;
            IF EM18.L:Z9 >= 32 THEN
              // 全部ずれる。左は 0、右は符号で埋まる
              EM1.L:Z1 := 0;
            ELSE
              EM1.L:Z1 := SHL(EM1.L:Z1, EM18.L:Z9);
            END_IF;
          ELSE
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
          END_IF;
          EM0:Z1 := 4;
        ELSIF Z5 = 18 THEN
          // length
          IF EM0:Z1 = 9 THEN
            // 鍵の配列の見出し。R[a] を書き換える前に読む
            Z4 := EM1:Z1;
            Z4 := Z4 * 52 + 2012 + Z9;
            EM18.L:Z9 := EM0:Z4;   // 組の数
          ELSE
            // スロットの見出し。R[a] を書き換える前に読む
            Z4 := EM1.L:Z1;
            Z4 := Z4 * 52 + 2012 + Z9;
            EM18.L:Z9 := EM0:Z4;   // 要素数
            IF EM0:Z1 = 7 THEN
              // 文字列は文字数を返す。バイト数ではない
              EM49:Z9 := 65535;   // 数えるだけ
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
              EM18.L:Z9 := EM47:Z9;
            END_IF;
          END_IF;
          EM1.L:Z1 := EM18.L:Z9;
          EM0:Z1 := 4;
        ELSIF Z5 = 19 THEN
          // empty?
          IF EM0:Z1 = 9 THEN
            // 鍵の配列の見出し。R[a] を書き換える前に読む
            Z4 := EM1:Z1;
            Z4 := Z4 * 52 + 2012 + Z9;
            EM18.L:Z9 := EM0:Z4;   // 組の数
          ELSE
            // スロットの見出し。R[a] を書き換える前に読む
            Z4 := EM1.L:Z1;
            Z4 := Z4 * 52 + 2012 + Z9;
            EM18.L:Z9 := EM0:Z4;   // 要素数
          END_IF;
          IF EM18.L:Z9 = 0 THEN
            EM1.L:Z1 := 1;
            EM0:Z1 := 3;
          ELSE
            EM1.L:Z1 := 0;
            EM0:Z1 := 2;
          END_IF;
        ELSIF Z5 = 20 THEN
          // <<
          IF EM0:Z1 = 4 THEN
            IF EM0:Z1 <> 4 THEN
              EM1:Z9 := 3;
              EM2:Z9 := 4;
              EXIT;
            END_IF;
            IF EM0:Z2 <> 4 THEN
              EM1:Z9 := 3;
              EM2:Z9 := 4;
              EXIT;
            END_IF;
            EM18.L:Z9 := EM1.L:Z2;   // 桁数
            IF EM18.L:Z9 < 0 THEN
              // 桁数が負なら向きが逆 (Ruby と同じ)
              EM18.L:Z9 := 0 - EM18.L:Z9;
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
            ELSE
              IF EM18.L:Z9 >= 32 THEN
                // 全部ずれる。左は 0、右は符号で埋まる
                EM1.L:Z1 := 0;
              ELSE
                EM1.L:Z1 := SHL(EM1.L:Z1, EM18.L:Z9);
              END_IF;
            END_IF;
            EM0:Z1 := 4;
          ELSIF EM0:Z1 = 7 THEN
            // 文字列は中身を継ぎ足す
            IF EM0:Z2 <> 7 THEN
              EM1:Z9 := 3;
              EM2:Z9 := 4;
              EXIT;
            END_IF;
            Z3 := EM1.L:Z1;
            Z3 := Z3 * 52 + 2012 + Z9;
            Z4 := EM1.L:Z2;
            Z4 := Z4 * 52 + 2012 + Z9;
            EM16.L:Z9 := EM0:Z3;
            EM18.L:Z9 := EM0:Z4;
            // 1 スロットに収まること
            Z5 := EM16.L:Z9 + EM18.L:Z9;
            IF Z5 > 96 THEN
              EM1:Z9 := 3;
              EM2:Z9 := 10;
              EXIT;
            END_IF;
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
          ELSIF EM0:Z1 = 8 THEN
            // スロットの見出し。R[a] を書き換える前に読む
            Z4 := EM1.L:Z1;
            Z4 := Z4 * 52 + 2012 + Z9;
            EM18.L:Z9 := EM0:Z4;   // 要素数
            IF EM18.L:Z9 >= 12 THEN
              // 1 スロットの容量がいっぱい
              EM1:Z9 := 3;
              EM2:Z9 := 10;
              EXIT;
            END_IF;
            // 末尾に足して要素数を 1 増やす
            EM16.L:Z9 := EM18.L:Z9;
            Z5 := EM16.L:Z9;
            Z5 := Z5 * 4 + Z4 + 4;
            EM1.L:Z5 := EM1.L:Z2;
            EM0:Z5 := EM0:Z2;
            Z6 := EM18.L:Z9;
            EM0:Z4 := Z6 + 1;
          ELSE
            // 実数とシンボルは区分の範囲に入ってしまうのでここで弾く
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
        ELSIF Z5 = 22 THEN
          // push
          // スロットの見出し。R[a] を書き換える前に読む
          Z4 := EM1.L:Z1;
          Z4 := Z4 * 52 + 2012 + Z9;
          EM18.L:Z9 := EM0:Z4;   // 要素数
          IF EM18.L:Z9 >= 12 THEN
            // 1 スロットの容量がいっぱい
            EM1:Z9 := 3;
            EM2:Z9 := 10;
            EXIT;
          END_IF;
          // 末尾に足して要素数を 1 増やす
          EM16.L:Z9 := EM18.L:Z9;
          Z5 := EM16.L:Z9;
          Z5 := Z5 * 4 + Z4 + 4;
          EM1.L:Z5 := EM1.L:Z2;
          EM0:Z5 := EM0:Z2;
          Z6 := EM18.L:Z9;
          EM0:Z4 := Z6 + 1;
        ELSIF Z5 = 23 THEN
          // key?
          // 鍵の配列の見出し。R[a] を書き換える前に読む
          Z4 := EM1:Z1;
          Z4 := Z4 * 52 + 2012 + Z9;
          EM18.L:Z9 := EM0:Z4;   // 組の数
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
            EM1.L:Z1 := 0;
            EM0:Z1 := 2;
          ELSE
            EM1.L:Z1 := 1;
            EM0:Z1 := 3;
          END_IF;
        ELSIF Z5 = 24 THEN
          // keys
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
          // 鍵の配列の見出し。R[a] を書き換える前に読む
          Z4 := EM1:Z1;
          Z4 := Z4 * 52 + 2012 + Z9;
          EM18.L:Z9 := EM0:Z4;   // 組の数
          Z5 := EM2:Z1;   // 値の配列
          Z5 := Z5 * 52 + 2012 + Z9;
          // 新しいスロットの見出し。組の数がそのまま要素数になる
          Z2 := EM3677:Z9 * 52 + 2012 + Z9;
          EM0:Z2 := EM18.L:Z9;
          // 写す。組の数 0 (空ハッシュ) では引き算もしない
          IF EM18.L:Z9 > 0 THEN
            Z8 := EM18.L:Z9;
            Z8 := Z8 - 1;
            FOR Z6 := 0 TO Z8 DO
              Z7 := Z6 * 4 + Z4 + 4;
              Z3 := Z6 * 4 + Z2 + 4;
              EM1.L:Z3 := EM1.L:Z7;
              EM0:Z3 := EM0:Z7;
            END_FOR;
          END_IF;
          // R[a] はハッシュから配列に変わる。値ワードを 32 ビットで書くので
          // 上位に入っていた値の配列のスロット番号も消える
          EM1.L:Z1 := EM3677:Z9;   // スロット番号
          EM0:Z1 := 8;
          // 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない
          IF EM3677:Z9 = EM39:Z9 THEN
            EM39:Z9 := EM39:Z9 + 1;
          END_IF;
        ELSIF Z5 = 25 THEN
          // values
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
          // 鍵の配列の見出し。R[a] を書き換える前に読む
          Z4 := EM1:Z1;
          Z4 := Z4 * 52 + 2012 + Z9;
          EM18.L:Z9 := EM0:Z4;   // 組の数
          Z5 := EM2:Z1;   // 値の配列
          Z5 := Z5 * 52 + 2012 + Z9;
          // 新しいスロットの見出し。組の数がそのまま要素数になる
          Z2 := EM3677:Z9 * 52 + 2012 + Z9;
          EM0:Z2 := EM18.L:Z9;
          // 写す。組の数 0 (空ハッシュ) では引き算もしない
          IF EM18.L:Z9 > 0 THEN
            Z8 := EM18.L:Z9;
            Z8 := Z8 - 1;
            FOR Z6 := 0 TO Z8 DO
              Z7 := Z6 * 4 + Z5 + 4;
              Z3 := Z6 * 4 + Z2 + 4;
              EM1.L:Z3 := EM1.L:Z7;
              EM0:Z3 := EM0:Z7;
            END_FOR;
          END_IF;
          // R[a] はハッシュから配列に変わる。値ワードを 32 ビットで書くので
          // 上位に入っていた値の配列のスロット番号も消える
          EM1.L:Z1 := EM3677:Z9;   // スロット番号
          EM0:Z1 := 8;
          // 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない
          IF EM3677:Z9 = EM39:Z9 THEN
            EM39:Z9 := EM39:Z9 + 1;
          END_IF;
        ELSIF Z5 = 26 THEN
          // []
          Z3 := (EM7:Z9 + 2) * 4 + EM32:Z9 + Z9;
          IF EM0:Z3 <> 4 THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
          IF EM0:Z2 <> 4 THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
          // デバイス参照から種別と幅を取り出す
          Z8 := EM2:Z1 / 16;   // アクセス幅
          Z5 := EM2:Z1 - Z8 * 16;   // デバイス種別
          // 個別ビットは読めない。1 要素が何ビットか決まらない
          IF Z8 = 5 THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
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
            EM2:Z9 := 4;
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
          EM18.L:Z9 := EM1.L:Z3;   // 個数
          EM44:Z9 := EM1:Z1 + EM1.L:Z2;   // 読み始め
          IF EM18.L:Z9 < 0 THEN
            // 個数が負なら nil (Ruby と同じ)
            EM1.L:Z1 := 0;
            EM0:Z1 := 1;
          ELSE
            IF EM18.L:Z9 > 12 THEN
              // 1 スロットの容量を超える個数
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
            Z4 := EM3677:Z9 * 52 + 2012 + Z9;
            EM0:Z4 := EM18.L:Z9;
            IF EM18.L:Z9 > 0 THEN
              Z7 := EM18.L:Z9;
              Z7 := Z7 - 1;
              FOR EM42:Z9 := 0 TO Z7 DO
                Z6 := EM42:Z9 * EM45:Z9 + EM44:Z9;   // 読み先
                Z3 := EM42:Z9 * 4 + Z4 + 4;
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
                    EM1.L:Z3 := EM0.L:Z6;
                    EM0:Z3 := 4;
                  ELSIF Z8 = 1 THEN
                    EM1.L:Z3 := EM0.U:Z6;
                    EM0:Z3 := 4;
                  ELSIF Z8 = 3 THEN
                    EM1.L:Z3 := EM0.D:Z6;
                    EM0:Z3 := 4;
                  ELSIF Z8 = 4 THEN
                    EM1.F:Z3 := EM0.F:Z6;
                    EM0:Z3 := 5;
                  ELSE
                    EM1.L:Z3 := EM0.S:Z6;
                    EM0:Z3 := 4;
                  END_IF;
                ELSIF Z5 = 1 THEN
                  IF Z8 = 2 THEN
                    EM1.L:Z3 := DM0.L:Z6;
                    EM0:Z3 := 4;
                  ELSIF Z8 = 1 THEN
                    EM1.L:Z3 := DM0.U:Z6;
                    EM0:Z3 := 4;
                  ELSIF Z8 = 3 THEN
                    EM1.L:Z3 := DM0.D:Z6;
                    EM0:Z3 := 4;
                  ELSIF Z8 = 4 THEN
                    EM1.F:Z3 := DM0.F:Z6;
                    EM0:Z3 := 5;
                  ELSE
                    EM1.L:Z3 := DM0.S:Z6;
                    EM0:Z3 := 4;
                  END_IF;
                ELSIF Z5 = 2 THEN
                  IF Z8 = 2 THEN
                    EM1.L:Z3 := ZF0.L:Z6;
                    EM0:Z3 := 4;
                  ELSIF Z8 = 1 THEN
                    EM1.L:Z3 := ZF0.U:Z6;
                    EM0:Z3 := 4;
                  ELSIF Z8 = 3 THEN
                    EM1.L:Z3 := ZF0.D:Z6;
                    EM0:Z3 := 4;
                  ELSIF Z8 = 4 THEN
                    EM1.F:Z3 := ZF0.F:Z6;
                    EM0:Z3 := 5;
                  ELSE
                    EM1.L:Z3 := ZF0.S:Z6;
                    EM0:Z3 := 4;
                  END_IF;
                ELSIF Z5 = 3 THEN
                  IF Z8 = 5 THEN
                    IF R0:Z6 THEN
                      EM1.L:Z3 := 1;
                      EM0:Z3 := 3;
                    ELSE
                      EM1.L:Z3 := 0;
                      EM0:Z3 := 2;
                    END_IF;
                  ELSE
                    IF Z8 = 2 THEN
                      EM1.L:Z3 := R0.L:Z6;
                      EM0:Z3 := 4;
                    ELSIF Z8 = 1 THEN
                      EM1.L:Z3 := R0.U:Z6;
                      EM0:Z3 := 4;
                    ELSIF Z8 = 3 THEN
                      EM1.L:Z3 := R0.D:Z6;
                      EM0:Z3 := 4;
                    ELSIF Z8 = 4 THEN
                      EM1.F:Z3 := R0.F:Z6;
                      EM0:Z3 := 5;
                    ELSE
                      EM1.L:Z3 := R0.S:Z6;
                      EM0:Z3 := 4;
                    END_IF;
                  END_IF;
                ELSIF Z5 = 4 THEN
                  IF Z8 = 5 THEN
                    IF MR0:Z6 THEN
                      EM1.L:Z3 := 1;
                      EM0:Z3 := 3;
                    ELSE
                      EM1.L:Z3 := 0;
                      EM0:Z3 := 2;
                    END_IF;
                  ELSE
                    IF Z8 = 2 THEN
                      EM1.L:Z3 := MR0.L:Z6;
                      EM0:Z3 := 4;
                    ELSIF Z8 = 1 THEN
                      EM1.L:Z3 := MR0.U:Z6;
                      EM0:Z3 := 4;
                    ELSIF Z8 = 3 THEN
                      EM1.L:Z3 := MR0.D:Z6;
                      EM0:Z3 := 4;
                    ELSIF Z8 = 4 THEN
                      EM1.F:Z3 := MR0.F:Z6;
                      EM0:Z3 := 5;
                    ELSE
                      EM1.L:Z3 := MR0.S:Z6;
                      EM0:Z3 := 4;
                    END_IF;
                  END_IF;
                ELSIF Z5 = 5 THEN
                  IF Z8 = 5 THEN
                    IF B0:Z6 THEN
                      EM1.L:Z3 := 1;
                      EM0:Z3 := 3;
                    ELSE
                      EM1.L:Z3 := 0;
                      EM0:Z3 := 2;
                    END_IF;
                  ELSE
                    IF Z8 = 2 THEN
                      EM1.L:Z3 := B0.L:Z6;
                      EM0:Z3 := 4;
                    ELSIF Z8 = 1 THEN
                      EM1.L:Z3 := B0.U:Z6;
                      EM0:Z3 := 4;
                    ELSIF Z8 = 3 THEN
                      EM1.L:Z3 := B0.D:Z6;
                      EM0:Z3 := 4;
                    ELSIF Z8 = 4 THEN
                      EM1.F:Z3 := B0.F:Z6;
                      EM0:Z3 := 5;
                    ELSE
                      EM1.L:Z3 := B0.S:Z6;
                      EM0:Z3 := 4;
                    END_IF;
                  END_IF;
                ELSIF Z5 = 6 THEN
                  IF Z8 = 5 THEN
                    IF LR0:Z6 THEN
                      EM1.L:Z3 := 1;
                      EM0:Z3 := 3;
                    ELSE
                      EM1.L:Z3 := 0;
                      EM0:Z3 := 2;
                    END_IF;
                  ELSE
                    IF Z8 = 2 THEN
                      EM1.L:Z3 := LR0.L:Z6;
                      EM0:Z3 := 4;
                    ELSIF Z8 = 1 THEN
                      EM1.L:Z3 := LR0.U:Z6;
                      EM0:Z3 := 4;
                    ELSIF Z8 = 3 THEN
                      EM1.L:Z3 := LR0.D:Z6;
                      EM0:Z3 := 4;
                    ELSIF Z8 = 4 THEN
                      EM1.F:Z3 := LR0.F:Z6;
                      EM0:Z3 := 5;
                    ELSE
                      EM1.L:Z3 := LR0.S:Z6;
                      EM0:Z3 := 4;
                    END_IF;
                  END_IF;
                ELSE
                  // 呼ぶ側が種別を確かめている。ここへは来ない
                END_IF;
              END_FOR;
            END_IF;
            // R[a] はデバイス参照から配列に変わる
            EM1.L:Z1 := EM3677:Z9;   // スロット番号
            EM0:Z1 := 8;
            // 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない
            IF EM3677:Z9 = EM39:Z9 THEN
              EM39:Z9 := EM39:Z9 + 1;
            END_IF;
          END_IF;
        ELSIF Z5 = 32 THEN
          // sub
          Z3 := (EM7:Z9 + 2) * 4 + EM32:Z9 + Z9;
          IF EM0:Z2 <> 7 THEN
            // 探す文字列
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
          IF EM0:Z3 <> 7 THEN
            // 置く文字列
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
          // **3 つめのオペランドは Z3 に載っています。** 組み立てで潰すので先に控える
          EM46:Z9 := EM1.L:Z3;   // 置く文字列のスロット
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
          Z4 := EM1.L:Z1;
          Z4 := Z4 * 52 + 2012 + Z9;
          EM47:Z9 := EM0:Z4;   // 元のバイト数
          Z4 := EM1.L:Z2;
          Z4 := Z4 * 52 + 2012 + Z9;
          EM49:Z9 := EM0:Z4;   // 探す長さ
          EM50:Z9 := EM47:Z9 + 1;   // 見つからない印
          IF EM49:Z9 = 0 THEN
            // 探す文字列が空。Ruby の sub と同じく先頭に挟む
            EM50:Z9 := 0;
          ELSE
            IF EM47:Z9 >= EM49:Z9 THEN
              EM48:Z9 := 0;
              Z6 := EM47:Z9 - EM49:Z9;   // 最後に試せる位置
              FOR EM42:Z9 := 0 TO Z6 DO
                IF EM50:Z9 > EM47:Z9 THEN
                  // まだ見つかっていないときだけ見る
                  Z4 := EM1.L:Z1;
                  Z4 := Z4 * 52 + 2012 + Z9;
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
                    EM44:Z9 := EM49:Z9 - 1;
                    FOR Z5 := 0 TO EM44:Z9 DO
                      IF EM43:Z9 = 1 THEN
                        // まだ合っているあいだだけ見る
                        Z4 := EM1.L:Z1;
                        Z4 := Z4 * 52 + 2012 + Z9;
                        EM45:Z9 := EM42:Z9 + Z5;   // 元の位置
                        Z8 := EM45:Z9 / 2;
                        Z7 := Z8 + Z4 + 4;
                        Z7 := EM0:Z7;
                        Z8 := Z7 / 256;
                        Z7 := Z7 - Z8 * 256;
                        IF EM45:Z9 - (EM45:Z9 / 2) * 2 = 0 THEN
                          Z7 := Z8;   // 偶数の位置は上位バイト
                        END_IF;
                        EM45:Z9 := Z7;   // 元のバイト
                        Z4 := EM1.L:Z2;
                        Z4 := Z4 * 52 + 2012 + Z9;
                        Z8 := Z5 / 2;
                        Z7 := Z8 + Z4 + 4;
                        Z7 := EM0:Z7;
                        Z8 := Z7 / 256;
                        Z7 := Z7 - Z8 * 256;
                        IF Z5 - (Z5 / 2) * 2 = 0 THEN
                          Z7 := Z8;   // 偶数の位置は上位バイト
                        END_IF;
                        IF EM45:Z9 <> Z7 THEN
                          EM43:Z9 := 0;
                        END_IF;
                      END_IF;
                    END_FOR;
                    IF EM43:Z9 = 1 THEN
                      EM50:Z9 := EM42:Z9;
                    END_IF;
                  END_IF;
                END_IF;
              END_FOR;
            END_IF;
          END_IF;
          IF EM50:Z9 > EM47:Z9 THEN
            // 見つからない。前半を全部、後半は無しにして元の写しにする
            EM43:Z9 := 0;
            EM50:Z9 := EM47:Z9;
            EM51:Z9 := EM47:Z9;
          ELSE
            EM43:Z9 := 1;
            EM51:Z9 := EM50:Z9 + EM49:Z9;   // 置き換えた後ろの続き
          END_IF;
          // 探す長さはもう使わない。**置く長さに持ち替える** (継ぎ足しが潰さない場所)
          Z4 := EM46:Z9;
          Z4 := Z4 * 52 + 2012 + Z9;
          EM49:Z9 := EM0:Z4;
          IF EM43:Z9 = 0 THEN
            EM49:Z9 := 0;   // 見つからないので置かない
          END_IF;
          // **置き換えは 1 か所だけ**なので結果の長さは先に決まる。FOR の外で見る
          Z5 := EM47:Z9 - EM51:Z9;   // 後半のバイト数
          Z6 := EM50:Z9 + EM49:Z9;
          Z6 := Z6 + Z5;
          IF Z6 > 96 THEN
            EM1:Z9 := 3;
            EM2:Z9 := 10;
            EXIT;
          END_IF;
          // 新しいスロットへ 前半 + 置く文字列 + 後半 を継ぎ足す
          Z3 := EM3677:Z9 * 52 + 2012 + Z9;
          EM0:Z3 := 0;
          EM16.L:Z9 := 0;   // 空から始める
          Z4 := EM1.L:Z1;
          Z4 := Z4 * 52 + 2012 + Z9;
          EM18.L:Z9 := EM50:Z9;   // 前半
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
          Z4 := EM46:Z9;
          Z4 := Z4 * 52 + 2012 + Z9;
          EM18.L:Z9 := EM49:Z9;   // 置く文字列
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
          Z4 := EM1.L:Z1;
          Z4 := Z4 * 52 + 2012 + Z9;
          EM18.L:Z9 := EM47:Z9 - EM51:Z9;   // 後半
          IF EM18.L:Z9 > 0 THEN
            Z6 := EM18.L:Z9;
            Z6 := Z6 - 1;
            FOR Z5 := 0 TO Z6 DO
              // 継ぎ足す元のバイトを 1 つ取り出す
              EM48:Z9 := EM51:Z9 + Z5;   // 元の位置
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
        ELSIF Z5 = 28 THEN
          // new
          // **組み込みクラスは作るものが違う。** メソッド表の行も持たない
          IF EM0:Z1 = 14 THEN
            IF EM1:Z1 = 2 THEN
              // **Hash.new は引数を取れません。** 既定値 (Hash.new(0)) を
              // 覚える場所が無いためです (見出しの空きが 1 ワードしかない)
              IF EM9:Z9 <> 0 THEN
                EM1:Z9 := 3;
                EM2:Z9 := 3;
                EXIT;
              END_IF;
              // ハッシュは配列 2 本。**別々に取る。** 回収が返すスロットは連続しない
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
              Z2 := EM3677:Z9 * 52 + 2012 + Z9;
              EM0:Z2 := 0;
              // **レジスタへ書くまで守る。** 2 本目の確保が回収を起こしたとき、
              // 1 本目はまだどのレジスタからも届かない
              EM3679:Z9 := EM3677:Z9 + 1;
              // 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない
              IF EM3677:Z9 = EM39:Z9 THEN
                EM39:Z9 := EM39:Z9 + 1;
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
              EM0:Z3 := 0;
              // 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない
              IF EM3677:Z9 = EM39:Z9 THEN
                EM39:Z9 := EM39:Z9 + 1;
              END_IF;
              EM1:Z1 := EM3679:Z9 - 1;   // 鍵の配列
              EM2:Z1 := EM3677:Z9;   // 値の配列
              EM0:Z1 := 9;
              // レジスタから届くようになったので守りを解く
              EM3679:Z9 := 0;
            ELSE
              IF EM9:Z9 > 2 THEN
                // Array.new が取るのは 0-2 個
                EM1:Z9 := 3;
                EM2:Z9 := 3;
                EXIT;
              END_IF;
              // **大きさは R[a+1] (枝の外で載せてある rhs)。** ここで載せ直すと
              // 「別の枝でアドレスを載せた」で生成器が止まります
              // 埋める値は R[a+2]。`[]` が使う鍵とは別にします (同じ理由)
              Z3 := (EM7:Z9 + 2) * 4 + EM32:Z9 + Z9;
              Z5 := 0;   // 要素数。引数なしは空配列
              IF EM9:Z9 > 0 THEN
                IF EM0:Z2 <> 4 THEN
                  EM1:Z9 := 3;
                  EM2:Z9 := 4;
                  EXIT;
                END_IF;
                IF EM1.L:Z2 < 0 THEN
                  EM1:Z9 := 3;
                  EM2:Z9 := 4;
                  EXIT;
                END_IF;
                IF EM1.L:Z2 > 12 THEN
                  // 1 スロットに収まらない大きさ
                  EM1:Z9 := 3;
                  EM2:Z9 := 10;
                  EXIT;
                END_IF;
                Z5 := EM1.L:Z2;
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
              Z4 := EM3677:Z9 * 52 + 2012 + Z9;
              EM0:Z4 := Z5;
              // 要素を埋める。引数が 2 つなら R[a+2]、1 つなら nil
              // 要素数 0 では 1 つも見ない (0 - 1 が 65535 になるのも避ける)
              IF Z5 > 0 THEN
                Z6 := Z5 - 1;
                FOR Z7 := 0 TO Z6 DO
                  Z8 := Z7 * 4 + Z4 + 4;
                  IF EM9:Z9 = 2 THEN
                    EM1.L:Z8 := EM1.L:Z3;
                    EM0:Z8 := EM0:Z3;
                  ELSE
                    EM1.L:Z8 := 0;
                    EM0:Z8 := 1;
                  END_IF;
                END_FOR;
              END_IF;
              EM1.L:Z1 := EM3677:Z9;   // スロット番号
              EM0:Z1 := 8;
              // 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない
              IF EM3677:Z9 = EM39:Z9 THEN
                EM39:Z9 := EM39:Z9 + 1;
              END_IF;
            END_IF;
          ELSE
            // クラス番号を控える。R[a] はオブジェクトで上書きする
            Z8 := EM1:Z1;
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
            EM0:Z3 := Z8;   // クラス番号
            // インスタンス変数は未代入 (TT_EMPTY) から始める
            Z4 := Z3 + 4;
            Z5 := Z4 + 47;
            FOR Z6 := Z4 TO Z5 DO
              EM0:Z6 := 0;
            END_FOR;
            // **値は スロット + 1。** 0 は main なのでスロット 0 と区別が付かない
            EM1.L:Z1 := EM3677:Z9 + 1;   // スロット番号 + 1
            EM0:Z1 := 10;
            // 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない
            IF EM3677:Z9 = EM39:Z9 THEN
              EM39:Z9 := EM39:Z9 + 1;
            END_IF;
            // initialize があれば呼ぶ。名前の ID はホストが load で書いている
            IF EM15:Z9 <> 0 THEN
              Z3 := Z8 * 32 + EM15:Z9 + 556 + Z9;
              Z5 := EM0:Z3;   // initialize の irep
              IF Z5 <> 0 THEN
                IF EM31:Z9 >= 16 THEN
                  // 呼び出しが深すぎる。PLC はメモリ固定なので上限で止めるしかない
                  EM1:Z9 := 3;
                  EM2:Z9 := 5;
                  EXIT;
                END_IF;
                // 戻り先を積む
                Z3 := EM31:Z9 * 10 + 396 + Z9;
                EM0:Z3 := EM0:Z9;
                EM1:Z3 := EM30:Z9;
                EM2:Z3 := EM32:Z9;
                EM4:Z3 := 65535;
                EM5:Z3 := 5;
                // レジスタ窓をずらす。呼ばれた側の R[0] が呼んだ側の R[a]
                EM32:Z9 := EM32:Z9 + EM7:Z9 * 4;
                EM3:Z3 := EM32:Z9;   // このフレームの窓 (OP_GETUPVAR が見る)
                EM31:Z9 := EM31:Z9 + 1;
                EM37:Z9 := EM9:Z9;
                EM30:Z9 := Z5;
                // IREP テーブルから実行中の irep の情報を写す
                Z1 := Z5 * 8 + EM38:Z9;
                EM33:Z9 := ZF98304:Z1;
                EM10:Z9 := ZF98305:Z1;
                EM34:Z9 := ZF98306:Z1;
                EM35:Z9 := ZF98307:Z1;
                EM11:Z9 := ZF98308:Z1;
                // レジスタ窓が領域からはみ出さないこと
                EM16:Z9 := EM32:Z9 + EM11:Z9 * 4;
                IF EM16:Z9 > 396 THEN
                  EM1:Z9 := 3;
                  EM2:Z9 := 5;
                  EXIT;
                END_IF;
                EM0:Z9 := 0;
              END_IF;
            END_IF;
          END_IF;
        ELSIF (Z5 >= 29) AND (Z5 <= 31) THEN
          // any? / all? / none?
          IF EM0:Z1 = 9 THEN
            // 鍵の配列の見出し。R[a] を書き換える前に読む
            Z4 := EM1:Z1;
            Z4 := Z4 * 52 + 2012 + Z9;
            EM18.L:Z9 := EM0:Z4;   // 組の数
            // 組は常に真。打ち切る値が真の側だけ、空かどうかで分かれる
            IF Z5 = 29 THEN
              // any?: 1 組でもあれば true、空なら false
              IF EM18.L:Z9 = 0 THEN
                EM1.L:Z1 := 0;
                EM0:Z1 := 2;
              ELSE
                EM1.L:Z1 := 1;
                EM0:Z1 := 3;
              END_IF;
            END_IF;
            IF Z5 = 30 THEN
              // all?: 組は真なので打ち切らない。常に true
              EM1.L:Z1 := 1;
              EM0:Z1 := 3;
            END_IF;
            IF Z5 = 31 THEN
              // none?: 1 組でもあれば false、空なら true
              IF EM18.L:Z9 = 0 THEN
                EM1.L:Z1 := 1;
                EM0:Z1 := 3;
              ELSE
                EM1.L:Z1 := 0;
                EM0:Z1 := 2;
              END_IF;
            END_IF;
          ELSE
            // 配列は中身を 1 つずつ見ます。**恒等ブロックを渡したものとして**
            // 反復に入れるので、フレームも判定もブロック付きと同じ道です
            // スロットの見出し。R[a] を書き換える前に読む
            Z4 := EM1.L:Z1;
            Z4 := Z4 * 52 + 2012 + Z9;
            EM18.L:Z9 := EM0:Z4;   // 要素数
            // 0 から 要素数-1 まで (iteration_range のコレクションの枝と同じ)
            EM16.L:Z9 := 0;
            EM18.L:Z9 := EM18.L:Z9 - 1;
            IF EM16.L:Z9 <= EM18.L:Z9 THEN
              IF EM31:Z9 >= 16 THEN
                // 呼び出しが深すぎる。PLC はメモリ固定なので上限で止めるしかない
                EM1:Z9 := 3;
                EM2:Z9 := 5;
                EXIT;
              END_IF;
              // 戻り先を積む
              Z3 := EM31:Z9 * 10 + 396 + Z9;
              EM0:Z3 := EM0:Z9;
              EM1:Z3 := EM30:Z9;
              EM2:Z3 := EM32:Z9;
              EM4:Z3 := 65535;
              EM5:Z3 := 1;
              // レジスタ窓をずらす。呼ばれた側の R[0] が呼んだ側の R[a]
              EM32:Z9 := EM32:Z9 + EM7:Z9 * 4;
              EM3:Z3 := EM32:Z9;   // このフレームの窓 (OP_GETUPVAR が見る)
              EM31:Z9 := EM31:Z9 + 1;
              // **述語は渡す値を種別で分けません。** R[0] の型タグで決まるので、
              // 種別が持つのは「ブロックの値をどう使うか」だけです
              IF Z5 = 29 THEN
                EM5:Z3 := 6;
              END_IF;
              IF Z5 = 30 THEN
                EM5:Z3 := 7;
              END_IF;
              IF Z5 = 31 THEN
                EM5:Z3 := 8;
              END_IF;
              // **恒等ブロックは最後の irep です。** 中身は `OP_RETURN R[1]` の
              // 2 バイトだけで、ホストがブロック無しの述語を見つけたときだけ
              // 足します (irep を 1 枠使うので、使わないプログラムでは出ません)
              Z6 := EM36:Z9 - 1;   // 本体の irep
              Z7 := 65535;   // 定義元は無い
              // 反復の状態と定義元をフレームに書く (Z3 は push_frame が指したまま)
              EM4:Z3 := Z7;
              EM6.L:Z3 := EM16.L:Z9;
              EM8.L:Z3 := EM18.L:Z9;
              // 渡す値と引数の数はどちらもフレームの種別で決まる。まとめて書く
              Z2 := 4 + EM32:Z9 + Z9;
              IF EM5:Z3 = 4 THEN
                // loop はブロックに何も渡さない。**引数の数だけ書く。**
                // Ruby の loop { |i| } も i は nil で、ここでは未代入のまま
                EM37:Z9 := 0;
              ELSIF EM5:Z3 = 1 THEN
                // times / upto は添字を渡す
                EM1.L:Z2 := EM16.L:Z9;
                EM0:Z2 := 4;
                EM37:Z9 := 1;
              ELSIF EM5:Z3 = 9 THEN
                // **Array.new も添字です。** R[0] が配列なので、下のコレクションの
                // 枝に落ちると要素を渡してしまいます。種別で見分けます
                // **旗を立てて 1 つの枝にまとめられません。** Z6 には移り先の irep が
                // 載っていて、空いている Z が無いためです (3 行なので分けた方が安い)
                EM1.L:Z2 := EM16.L:Z9;
                EM0:Z2 := 4;
                EM37:Z9 := 1;
              ELSE
                // **残りはコレクションの反復です** (each / any? / all? / none?)。
                // 渡す値は種別ではなく **R[0] (レシーバ) の型タグ**で決まります。
                // 述語は配列とハッシュで種別を分けていないためです
                Z4 := 0 + EM32:Z9 + Z9;   // 窓をずらした後の R[0] がレシーバ
                IF EM0:Z4 = 9 THEN
                  // ハッシュは鍵と値を渡す
                  Z7 := EM1:Z4;   // スロット番号
                  Z7 := Z7 * 52 + 2012 + Z9;
                  Z5 := EM16.L:Z9;
                  Z5 := Z5 * 4 + Z7 + 4;
                  EM1.L:Z2 := EM1.L:Z5;
                  EM0:Z2 := EM0:Z5;
                  Z2 := 2 * 4 + EM32:Z9 + Z9;   // R[2] に値
                  Z7 := EM2:Z4;   // スロット番号
                  Z7 := Z7 * 52 + 2012 + Z9;
                  Z5 := EM16.L:Z9;
                  Z5 := Z5 * 4 + Z7 + 4;
                  EM1.L:Z2 := EM1.L:Z5;
                  EM0:Z2 := EM0:Z5;
                  EM37:Z9 := 2;
                ELSE
                  // 配列はその位置の要素を渡す
                  // **スロット番号は 2 つ目のスクラッチへ。** 1 つ目には反復の添字が
                  // 載っていて、これから要素の位置を出すのに使う
                  Z7 := EM1.L:Z4;   // スロット番号
                  Z7 := Z7 * 52 + 2012 + Z9;
                  Z5 := EM16.L:Z9;
                  Z5 := Z5 * 4 + Z7 + 4;
                  EM1.L:Z2 := EM1.L:Z5;
                  EM0:Z2 := EM0:Z5;
                  EM37:Z9 := 1;
                END_IF;
              END_IF;
              EM30:Z9 := Z6;
              // IREP テーブルから実行中の irep の情報を写す
              Z1 := Z6 * 8 + EM38:Z9;
              EM33:Z9 := ZF98304:Z1;
              EM10:Z9 := ZF98305:Z1;
              EM34:Z9 := ZF98306:Z1;
              EM35:Z9 := ZF98307:Z1;
              EM11:Z9 := ZF98308:Z1;
              // レジスタ窓が領域からはみ出さないこと
              EM16:Z9 := EM32:Z9 + EM11:Z9 * 4;
              IF EM16:Z9 > 396 THEN
                EM1:Z9 := 3;
                EM2:Z9 := 5;
                EXIT;
              END_IF;
              EM0:Z9 := 0;
            ELSE
              // 空の配列。1 回も回らないのでここで答えが決まる
              IF Z5 = 29 THEN
                // any?: 空なら false
                EM1.L:Z1 := 0;
                EM0:Z1 := 2;
              END_IF;
              IF Z5 = 30 THEN
                // all?: 空なら true
                EM1.L:Z1 := 1;
                EM0:Z1 := 3;
              END_IF;
              IF Z5 = 31 THEN
                // none?: 空なら true
                EM1.L:Z1 := 1;
                EM0:Z1 := 3;
              END_IF;
            END_IF;
          END_IF;
        ELSE
          // 未対応のメソッド (ブロックを取るメソッドをブロック無しで呼んだ場合も含む)
          EM1:Z9 := 3;
          EM2:Z9 := 3;
          EXIT;
        END_IF;
      ELSE
        IF Z6 = 0 THEN
          // 組み込みでもユーザー定義でもない
          EM1:Z9 := 3;
          EM2:Z9 := 3;
          EXIT;
        END_IF;
        // 探索の行。レシーバのクラス (main は 0 行目)
        Z7 := 0;
        IF EM0:Z1 = 13 THEN
          // レシーバがクラスそのもの。クラスメソッドの行を引く
          Z3 := EM38:Z9 + 31672 + EM1:Z1;
          Z7 := ZF98304:Z3;
          IF Z7 = 0 THEN
            // このクラスに def self. が無い
            EM1:Z9 := 3;
            EM2:Z9 := 3;
            EXIT;
          END_IF;
        END_IF;
        IF EM0:Z1 = 10 THEN
          // オブジェクトは見出しのクラス番号。値は スロット + 1 (0 は main)
          IF EM1:Z1 <> 0 THEN
            Z7 := (EM1:Z1 - 1) * 52 + 2012 + Z9;
            Z7 := EM0:Z7;
          END_IF;
        END_IF;
        Z7 := Z7 * 32;
        Z3 := Z7 + Z6 + 556 + Z9;
        Z5 := EM0:Z3;   // 本体の irep 番号
        IF Z5 = 0 THEN
          // まだ def が実行されていない
          EM1:Z9 := 3;
          EM2:Z9 := 3;
          EXIT;
        END_IF;
        IF EM31:Z9 >= 16 THEN
          // 呼び出しが深すぎる。PLC はメモリ固定なので上限で止めるしかない
          EM1:Z9 := 3;
          EM2:Z9 := 5;
          EXIT;
        END_IF;
        // 戻り先を積む
        Z3 := EM31:Z9 * 10 + 396 + Z9;
        EM0:Z3 := EM0:Z9;
        EM1:Z3 := EM30:Z9;
        EM2:Z3 := EM32:Z9;
        EM4:Z3 := 65535;
        EM5:Z3 := 0;
        // レジスタ窓をずらす。呼ばれた側の R[0] が呼んだ側の R[a]
        EM32:Z9 := EM32:Z9 + EM7:Z9 * 4;
        EM3:Z3 := EM32:Z9;   // このフレームの窓 (OP_GETUPVAR が見る)
        EM31:Z9 := EM31:Z9 + 1;
        EM37:Z9 := EM9:Z9;
        EM30:Z9 := Z5;
        // IREP テーブルから実行中の irep の情報を写す
        Z1 := Z5 * 8 + EM38:Z9;
        EM33:Z9 := ZF98304:Z1;
        EM10:Z9 := ZF98305:Z1;
        EM34:Z9 := ZF98306:Z1;
        EM35:Z9 := ZF98307:Z1;
        EM11:Z9 := ZF98308:Z1;
        // レジスタ窓が領域からはみ出さないこと
        EM16:Z9 := EM32:Z9 + EM11:Z9 * 4;
        IF EM16:Z9 > 396 THEN
          EM1:Z9 := 3;
          EM2:Z9 := 5;
          EXIT;
        END_IF;
        EM0:Z9 := 0;
      END_IF;

    ELSIF EM6:Z9 = 48 THEN
      // OP_SENDB (BBB): R[a].symbols[b](R[a+1]..) { ブロック }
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
      // シンボル表参照 (4ワード/エントリ)
      Z3 := EM8:Z9 * 4 + EM35:Z9;
      Z5 := ZF98304:Z3;   // メソッド番号
      Z7 := Z3 + 2;
      Z8 := ZF98304:Z7;   // 引数の数
      Z7 := Z3 + 3;
      Z4 := ZF98304:Z7;   // シンボル種別
      IF Z4 <> 2 THEN
        EM1:Z9 := 3;
        EM2:Z9 := 3;
        EXIT;
      END_IF;
      // ブロックを取るメソッドはレシーバの型で並んでいるため連続していない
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
        // ブロックを取らないメソッドにブロックを渡した
        EM1:Z9 := 3;
        EM2:Z9 := 3;
        EXIT;
      END_IF;
      // **new だけ引数の数を突き合わせません** (ブロック無しと同じ理由)
      IF Z5 <> 28 THEN
        IF EM9:Z9 <> Z8 THEN
          EM1:Z9 := 3;
          EM2:Z9 := 3;
          EXIT;
        END_IF;
      END_IF;
      Z1 := EM7:Z9 * 4 + EM32:Z9 + Z9;
      // メソッド番号の区分ごとにレシーバのタグの範囲を見る (METHOD_RECEIVER_GROUPS)
      // 3 未満 (!= と !) はどの型でも呼べる
      IF Z5 >= 3 THEN
        IF Z5 <= 17 THEN
          // 数値 (タグ 4-5)
          IF (EM0:Z1 < 4) OR (EM0:Z1 > 5) THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
        ELSIF Z5 <= 19 THEN
          // 文字列・配列・ハッシュ (タグ 7-9)
          IF (EM0:Z1 < 7) OR (EM0:Z1 > 9) THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
        ELSIF Z5 <= 20 THEN
          // 整数・文字列・配列 (タグ 4-8)
          IF (EM0:Z1 < 4) OR (EM0:Z1 > 8) THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
        ELSIF Z5 <= 21 THEN
          // 配列・ハッシュ (タグ 8-9)
          IF (EM0:Z1 < 8) OR (EM0:Z1 > 9) THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
        ELSIF Z5 <= 22 THEN
          // 配列 (タグ 8)
          IF EM0:Z1 <> 8 THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
        ELSIF Z5 <= 25 THEN
          // ハッシュ (タグ 9)
          IF EM0:Z1 <> 9 THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
        ELSIF Z5 <= 26 THEN
          // デバイス参照 (タグ 11)
          IF EM0:Z1 <> 11 THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
        ELSIF Z5 <= 27 THEN
          // self (タグ 10)
          IF EM0:Z1 <> 10 THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
        ELSIF Z5 <= 28 THEN
          // クラス (タグ 13-14)
          IF (EM0:Z1 < 13) OR (EM0:Z1 > 14) THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
        ELSIF Z5 <= 31 THEN
          // 配列・ハッシュ (タグ 8-9)
          IF (EM0:Z1 < 8) OR (EM0:Z1 > 9) THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
        ELSE
          // 文字列 (タグ 7)
          IF EM0:Z1 <> 7 THEN
            EM1:Z9 := 3;
            EM2:Z9 := 4;
            EXIT;
          END_IF;
        END_IF;
      END_IF;
      // ブロックは引数の後ろ R[a + 引数の数 + 1] にある
      Z3 := (EM7:Z9 + EM9:Z9 + 1) * 4 + EM32:Z9 + Z9;
      IF EM0:Z3 <> 12 THEN
        EM1:Z9 := 3;
        EM2:Z9 := 9;
        EXIT;
      END_IF;
      IF Z5 = 27 THEN
        // loop は上限が無い。どちらも 0 にしておき、比較は種別で飛ばす
        EM16.L:Z9 := 0;
        EM18.L:Z9 := 0;
      ELSIF Z5 = 11 THEN
        // n.times は 0 から n-1 まで
        EM16.L:Z9 := 0;
        EM18.L:Z9 := EM1.L:Z1 - 1;
      ELSIF Z5 = 28 THEN
        IF EM0:Z1 <> 14 THEN
          EM1:Z9 := 3;
          EM2:Z9 := 4;
          EXIT;
        END_IF;
        IF EM1:Z1 <> 1 THEN
          EM1:Z9 := 3;
          EM2:Z9 := 4;
          EXIT;
        END_IF;
        // **鍵は upto と分けます。** 同じ鍵だと「別の枝でアドレスを載せた」
        // で生成器が止まります (どちらも R[a+1] を見る別の枝)
        Z2 := (EM7:Z9 + 1) * 4 + EM32:Z9 + Z9;
        IF EM0:Z2 <> 4 THEN
          EM1:Z9 := 3;
          EM2:Z9 := 4;
          EXIT;
        END_IF;
        IF EM1.L:Z2 < 0 THEN
          EM1:Z9 := 3;
          EM2:Z9 := 4;
          EXIT;
        END_IF;
        IF EM1.L:Z2 > 12 THEN
          // 1 スロットに収まらない大きさ
          EM1:Z9 := 3;
          EM2:Z9 := 10;
          EXIT;
        END_IF;
        // **要素数は Z8 に置きます。** Z5 はメソッド番号で、
        // この後の enter_iteration が種別を決めるのに読みます
        Z8 := EM1.L:Z2;   // 要素数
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
        Z4 := EM3677:Z9 * 52 + 2012 + Z9;
        EM0:Z4 := Z8;
        // **先に nil で埋めます。** ブロックが途中で break しても、
        // 書いていない要素を値スロットとして読まれないようにするため
        IF Z8 > 0 THEN
          Z6 := Z8 - 1;
          FOR Z7 := 0 TO Z6 DO
            Z1 := Z7 * 4 + Z4 + 4;
            EM1.L:Z1 := 0;
            EM0:Z1 := 1;
          END_FOR;
        END_IF;
        // **R[a] を配列で潰します。** これが呼び出しの値になり、
        // 反復の間は R[0] として書き込む先を引くのにも使います
        Z3 := EM7:Z9 * 4 + EM32:Z9 + Z9;
        EM1.L:Z3 := EM3677:Z9;   // スロット番号
        EM0:Z3 := 8;
        // 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない
        IF EM3677:Z9 = EM39:Z9 THEN
          EM39:Z9 := EM39:Z9 + 1;
        END_IF;
        // 0 から 要素数-1 まで。0 個なら 1 回も回らない
        EM16.L:Z9 := 0;
        EM18.L:Z9 := Z8 - 1;
      ELSIF Z5 = 12 THEN
        // a.upto(b) は a から b まで
        Z2 := (EM7:Z9 + 1) * 4 + EM32:Z9 + Z9;
        IF EM0:Z2 <> 4 THEN
          EM1:Z9 := 3;
          EM2:Z9 := 4;
          EXIT;
        END_IF;
        EM16.L:Z9 := EM1.L:Z1;
        EM18.L:Z9 := EM1.L:Z2;
      ELSE
        // **残りはコレクションの反復です** (each / any? / all? / none?)。
        // 0 から要素数-1 まで回り、数え方はどれも同じ
        // ハッシュは組の数。どちらも Z5 (メソッド番号) を壊さない方で読む
        IF EM0:Z1 = 9 THEN
          // 鍵の配列の見出し。R[a] を書き換える前に読む
          Z4 := EM1:Z1;
          Z4 := Z4 * 52 + 2012 + Z9;
          EM18.L:Z9 := EM0:Z4;   // 組の数
        ELSE
          // スロットの見出し。R[a] を書き換える前に読む
          Z4 := EM1.L:Z1;
          Z4 := Z4 * 52 + 2012 + Z9;
          EM18.L:Z9 := EM0:Z4;   // 要素数
        END_IF;
        EM16.L:Z9 := 0;
        EM18.L:Z9 := EM18.L:Z9 - 1;
      END_IF;
      IF EM16.L:Z9 <= EM18.L:Z9 THEN
        IF EM31:Z9 >= 16 THEN
          // 呼び出しが深すぎる。PLC はメモリ固定なので上限で止めるしかない
          EM1:Z9 := 3;
          EM2:Z9 := 5;
          EXIT;
        END_IF;
        // 戻り先を積む
        Z3 := EM31:Z9 * 10 + 396 + Z9;
        EM0:Z3 := EM0:Z9;
        EM1:Z3 := EM30:Z9;
        EM2:Z3 := EM32:Z9;
        EM4:Z3 := 65535;
        EM5:Z3 := 1;
        // レジスタ窓をずらす。呼ばれた側の R[0] が呼んだ側の R[a]
        EM32:Z9 := EM32:Z9 + EM7:Z9 * 4;
        EM3:Z3 := EM32:Z9;   // このフレームの窓 (OP_GETUPVAR が見る)
        EM31:Z9 := EM31:Z9 + 1;
        IF Z5 = 21 THEN
          // each はブロックに添字ではなく要素を渡す
          // ハッシュは鍵と値の 2 つを渡すので種別を分ける
          Z4 := 0 + EM32:Z9 + Z9;   // 窓をずらした後の R[0] がレシーバ
          IF EM0:Z4 = 9 THEN
            EM5:Z3 := 3;
          ELSE
            EM5:Z3 := 2;
          END_IF;
        END_IF;
        IF Z5 = 27 THEN
          // loop は上限が無く、ブロックに渡す値も無い
          EM5:Z3 := 4;
        END_IF;
        // **述語は渡す値を種別で分けません。** R[0] の型タグで決まるので、
        // 種別が持つのは「ブロックの値をどう使うか」だけです
        IF Z5 = 29 THEN
          EM5:Z3 := 6;
        END_IF;
        IF Z5 = 30 THEN
          EM5:Z3 := 7;
        END_IF;
        IF Z5 = 31 THEN
          EM5:Z3 := 8;
        END_IF;
        IF Z5 = 28 THEN
          // Array.new はブロックの値を要素へ書く。渡すのは添字
          EM5:Z3 := 9;
        END_IF;
        // 窓をずらした後、ブロックは R[引数の数 + 1] にある
        Z2 := (EM9:Z9 + 1) * 4 + EM32:Z9 + Z9;
        Z6 := EM1:Z2;   // 本体の irep
        Z7 := EM2:Z2;   // 定義元のフレーム
        // 反復の状態と定義元をフレームに書く (Z3 は push_frame が指したまま)
        EM4:Z3 := Z7;
        EM6.L:Z3 := EM16.L:Z9;
        EM8.L:Z3 := EM18.L:Z9;
        // 渡す値と引数の数はどちらもフレームの種別で決まる。まとめて書く
        Z2 := 4 + EM32:Z9 + Z9;
        IF EM5:Z3 = 4 THEN
          // loop はブロックに何も渡さない。**引数の数だけ書く。**
          // Ruby の loop { |i| } も i は nil で、ここでは未代入のまま
          EM37:Z9 := 0;
        ELSIF EM5:Z3 = 1 THEN
          // times / upto は添字を渡す
          EM1.L:Z2 := EM16.L:Z9;
          EM0:Z2 := 4;
          EM37:Z9 := 1;
        ELSIF EM5:Z3 = 9 THEN
          // **Array.new も添字です。** R[0] が配列なので、下のコレクションの
          // 枝に落ちると要素を渡してしまいます。種別で見分けます
          // **旗を立てて 1 つの枝にまとめられません。** Z6 には移り先の irep が
          // 載っていて、空いている Z が無いためです (3 行なので分けた方が安い)
          EM1.L:Z2 := EM16.L:Z9;
          EM0:Z2 := 4;
          EM37:Z9 := 1;
        ELSE
          // **残りはコレクションの反復です** (each / any? / all? / none?)。
          // 渡す値は種別ではなく **R[0] (レシーバ) の型タグ**で決まります。
          // 述語は配列とハッシュで種別を分けていないためです
          Z4 := 0 + EM32:Z9 + Z9;   // 窓をずらした後の R[0] がレシーバ
          IF EM0:Z4 = 9 THEN
            // ハッシュは鍵と値を渡す
            Z7 := EM1:Z4;   // スロット番号
            Z7 := Z7 * 52 + 2012 + Z9;
            Z5 := EM16.L:Z9;
            Z5 := Z5 * 4 + Z7 + 4;
            EM1.L:Z2 := EM1.L:Z5;
            EM0:Z2 := EM0:Z5;
            Z2 := 2 * 4 + EM32:Z9 + Z9;   // R[2] に値
            Z7 := EM2:Z4;   // スロット番号
            Z7 := Z7 * 52 + 2012 + Z9;
            Z5 := EM16.L:Z9;
            Z5 := Z5 * 4 + Z7 + 4;
            EM1.L:Z2 := EM1.L:Z5;
            EM0:Z2 := EM0:Z5;
            EM37:Z9 := 2;
          ELSE
            // 配列はその位置の要素を渡す
            // **スロット番号は 2 つ目のスクラッチへ。** 1 つ目には反復の添字が
            // 載っていて、これから要素の位置を出すのに使う
            Z7 := EM1.L:Z4;   // スロット番号
            Z7 := Z7 * 52 + 2012 + Z9;
            Z5 := EM16.L:Z9;
            Z5 := Z5 * 4 + Z7 + 4;
            EM1.L:Z2 := EM1.L:Z5;
            EM0:Z2 := EM0:Z5;
            EM37:Z9 := 1;
          END_IF;
        END_IF;
        EM30:Z9 := Z6;
        // IREP テーブルから実行中の irep の情報を写す
        Z1 := Z6 * 8 + EM38:Z9;
        EM33:Z9 := ZF98304:Z1;
        EM10:Z9 := ZF98305:Z1;
        EM34:Z9 := ZF98306:Z1;
        EM35:Z9 := ZF98307:Z1;
        EM11:Z9 := ZF98308:Z1;
        // レジスタ窓が領域からはみ出さないこと
        EM16:Z9 := EM32:Z9 + EM11:Z9 * 4;
        IF EM16:Z9 > 396 THEN
          EM1:Z9 := 3;
          EM2:Z9 := 5;
          EXIT;
        END_IF;
        EM0:Z9 := 0;
      ELSE
        // 1 回も回らないとき。each / times / upto はレシーバがそのまま値になる
        // **述語だけは答えを書きます。** 空の any? は false、all? と none? は
        // true で、1 回も回らないのでフレームを積まずにここで決まります
        IF Z5 = 29 THEN
          // any?: 空なら false
          EM1.L:Z1 := 0;
          EM0:Z1 := 2;
        END_IF;
        IF Z5 = 30 THEN
          // all?: 空なら true
          EM1.L:Z1 := 1;
          EM0:Z1 := 3;
        END_IF;
        IF Z5 = 31 THEN
          // none?: 空なら true
          EM1.L:Z1 := 1;
          EM0:Z1 := 3;
        END_IF;
      END_IF;

    ELSIF EM6:Z9 = 52 THEN
      // OP_ENTER (W): 引数の数を検査し、残りのレジスタを空にする
      // 24bit big-endian。16ビットに収まらないため上位バイトと下位2バイトに分ける
      Z1 := EM0:Z9 + EM33:Z9;
      EM7:Z9 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      Z1 := EM0:Z9 + EM33:Z9;
      Z3 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      Z1 := EM0:Z9 + EM33:Z9;
      Z4 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      EM8:Z9 := Z3 * 256 + Z4;   // aspec の下位2バイト
      EM72:Z9 := 0;
      // 必須引数の数 = aspec >> 18。上位バイトを 4 で割った値と同じ
      Z3 := EM7:Z9 / 4;
      IF EM7:Z9 <> Z3 * 4 THEN
        // 必須引数以外の指定 (省略可能・可変長・キーワード) は未対応
        EM1:Z9 := 3;
        EM2:Z9 := 6;
        EXIT;
      END_IF;
      IF EM8:Z9 <> 0 THEN
        EM1:Z9 := 3;
        EM2:Z9 := 6;
        EXIT;
      END_IF;
      // ブロックは引数の数を検査しない。Ruby は足りなければ nil、余れば捨てる
      // (引数を書かないブロックでも times は 1 個渡す)
      Z4 := 0;
      IF EM31:Z9 > 0 THEN
        Z5 := (EM31:Z9 - 1) * 10 + 396 + Z9;
        IF EM5:Z5 >= 1 THEN
          Z4 := 1;
        END_IF;
      END_IF;
      IF Z4 = 0 THEN
        IF EM37:Z9 <> Z3 THEN
          // 実引数の数が定義と違う
          EM1:Z9 := 3;
          EM2:Z9 := 6;
          EXIT;
        END_IF;
      END_IF;
      // 引数の後ろのレジスタを空にする (未代入のローカル変数は偽になる)
      // 受け取れなかった引数も空になる (Ruby の nil に相当)
      IF EM37:Z9 < Z3 THEN
        Z3 := EM37:Z9;
      END_IF;
      Z4 := (Z3 + 1) * 4 + EM32:Z9 + Z9;
      Z5 := EM11:Z9 * 4 + EM32:Z9 + Z9 - 1;
      IF Z4 <= Z5 THEN
        FOR Z6 := Z4 TO Z5 DO
          EM0:Z6 := 0;
        END_FOR;
      END_IF;

    ELSIF EM6:Z9 = 56 THEN
      // OP_RETURN (B): R[b] を返して呼び出し元へ (トップレベルでは VM 停止)
      Z1 := EM0:Z9 + EM33:Z9;
      EM7:Z9 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      EM72:Z9 := 0;
      IF EM31:Z9 = 0 THEN
        // トップレベルの return は VM 停止
        EM1:Z9 := 2;
        EXIT;
      ELSE
        Z3 := (EM31:Z9 - 1) * 10 + 396 + Z9;
        // **new は戻り値を写さない。** R[0] に残っているのは確保した
        // オブジェクトで、それがそのまま Counter.new の値になる
        IF EM5:Z3 = 5 THEN
          EM31:Z9 := EM31:Z9 - 1;
          // 外した段がそのまま戻り先。減らした後なので top_frame_expr ではない
          Z3 := EM31:Z9 * 10 + 396 + Z9;
          EM0:Z9 := EM0:Z3;
          Z5 := EM1:Z3;
          EM32:Z9 := EM2:Z3;
          EM30:Z9 := Z5;
          // IREP テーブルから実行中の irep の情報を写す
          Z1 := Z5 * 8 + EM38:Z9;
          EM33:Z9 := ZF98304:Z1;
          EM10:Z9 := ZF98305:Z1;
          EM34:Z9 := ZF98306:Z1;
          EM35:Z9 := ZF98307:Z1;
          EM11:Z9 := ZF98308:Z1;
        ELSE
          IF EM5:Z3 >= 1 THEN
            IF EM5:Z3 = 9 THEN
              Z1 := EM7:Z9 * 4 + EM32:Z9 + Z9;
              Z4 := 0 + EM32:Z9 + Z9;   // 窓をずらした後の R[0] が配列
              Z2 := EM1.L:Z4 * 52 + 2012 + Z9;
              Z2 := EM6.L:Z3 * 4 + Z2 + 4;
              EM1.L:Z2 := EM1.L:Z1;
              EM0:Z2 := EM0:Z1;
            END_IF;
            EM59:Z9 := 0;
            IF EM5:Z3 >= 6 THEN
              // **鍵と Z の両方を分けます。** 鍵が同じだと「別の枝でアドレスを
              // 載せた」で生成器が止まり (ふつうの return も同じ場所を使う)、
              // **Z が同じだと黙って後の方だけが残ります。** 既定は [:reg, :a]
              // 以外すべて Z2 なので、ここは Z1 を名指しします。Z1 はこの時点で
              // 命令の取り出しを終えていて空いています (Z3 はフレーム)
              Z1 := EM7:Z9 * 4 + EM32:Z9 + Z9;
              Z2 := 0 + EM32:Z9 + Z9;
              IF EM5:Z3 = 6 THEN
                // any?: ブロックの値が真なら打ち切って true を返す
                IF EM0:Z1 > 2 THEN
                  EM1.L:Z2 := 1;
                  EM0:Z2 := 3;
                  EM59:Z9 := 1;
                END_IF;
              END_IF;
              IF EM5:Z3 = 7 THEN
                // all?: ブロックの値が偽なら打ち切って false を返す
                IF EM0:Z1 <= 2 THEN
                  EM1.L:Z2 := 0;
                  EM0:Z2 := 2;
                  EM59:Z9 := 1;
                END_IF;
              END_IF;
              IF EM5:Z3 = 8 THEN
                // none?: ブロックの値が真なら打ち切って false を返す
                IF EM0:Z1 > 2 THEN
                  EM1.L:Z2 := 0;
                  EM0:Z2 := 2;
                  EM59:Z9 := 1;
                END_IF;
              END_IF;
            END_IF;
            EM16.L:Z9 := EM6.L:Z3 + 1;
            IF EM5:Z3 = 4 THEN
              // loop は上限が無い。**break でしか終わらない。**
              // 上限に合わせて必ず次の回へ入れる (添字は数えないので 0 のまま)
              EM16.L:Z9 := EM8.L:Z3;
            END_IF;
            IF EM59:Z9 <> 0 THEN
              // 述語が答えを出した。残りは見ずに終わらせる
              EM16.L:Z9 := EM8.L:Z3 + 1;
            END_IF;
            IF EM16.L:Z9 <= EM8.L:Z3 THEN
              // 次の回。PC を 0 に戻し、ブロックの引数を更新するだけ
              // irep もレジスタ窓もそのまま使い回す
              EM6.L:Z3 := EM16.L:Z9;
              Z2 := 4 + EM32:Z9 + Z9;
              IF EM5:Z3 = 4 THEN
                // loop はブロックに何も渡さない。**引数の数だけ書く。**
                // Ruby の loop { |i| } も i は nil で、ここでは未代入のまま
                EM37:Z9 := 0;
              ELSIF EM5:Z3 = 1 THEN
                // times / upto は添字を渡す
                EM1.L:Z2 := EM16.L:Z9;
                EM0:Z2 := 4;
                EM37:Z9 := 1;
              ELSIF EM5:Z3 = 9 THEN
                // **Array.new も添字です。** R[0] が配列なので、下のコレクションの
                // 枝に落ちると要素を渡してしまいます。種別で見分けます
                // **旗を立てて 1 つの枝にまとめられません。** Z6 には移り先の irep が
                // 載っていて、空いている Z が無いためです (3 行なので分けた方が安い)
                EM1.L:Z2 := EM16.L:Z9;
                EM0:Z2 := 4;
                EM37:Z9 := 1;
              ELSE
                // **残りはコレクションの反復です** (each / any? / all? / none?)。
                // 渡す値は種別ではなく **R[0] (レシーバ) の型タグ**で決まります。
                // 述語は配列とハッシュで種別を分けていないためです
                Z4 := 0 + EM32:Z9 + Z9;   // 窓をずらした後の R[0] がレシーバ
                IF EM0:Z4 = 9 THEN
                  // ハッシュは鍵と値を渡す
                  Z7 := EM1:Z4;   // スロット番号
                  Z7 := Z7 * 52 + 2012 + Z9;
                  Z5 := EM16.L:Z9;
                  Z5 := Z5 * 4 + Z7 + 4;
                  EM1.L:Z2 := EM1.L:Z5;
                  EM0:Z2 := EM0:Z5;
                  Z2 := 2 * 4 + EM32:Z9 + Z9;   // R[2] に値
                  Z7 := EM2:Z4;   // スロット番号
                  Z7 := Z7 * 52 + 2012 + Z9;
                  Z5 := EM16.L:Z9;
                  Z5 := Z5 * 4 + Z7 + 4;
                  EM1.L:Z2 := EM1.L:Z5;
                  EM0:Z2 := EM0:Z5;
                  EM37:Z9 := 2;
                ELSE
                  // 配列はその位置の要素を渡す
                  // **スロット番号は 2 つ目のスクラッチへ。** 1 つ目には反復の添字が
                  // 載っていて、これから要素の位置を出すのに使う
                  Z7 := EM1.L:Z4;   // スロット番号
                  Z7 := Z7 * 52 + 2012 + Z9;
                  Z5 := EM16.L:Z9;
                  Z5 := Z5 * 4 + Z7 + 4;
                  EM1.L:Z2 := EM1.L:Z5;
                  EM0:Z2 := EM0:Z5;
                  EM37:Z9 := 1;
                END_IF;
              END_IF;
              EM0:Z9 := 0;
            ELSE
              // 反復の終わり。R[0] にはレシーバが残っており、それが呼び出しの値になる
              // **述語だけは R[0] を答えに書き換えます。** 打ち切ったときは
              // predicate_decision が書いてあるので、尽きたときだけここで書く
              IF EM59:Z9 = 0 THEN
                IF EM5:Z3 >= 6 THEN
                  Z2 := 0 + EM32:Z9 + Z9;
                  IF EM5:Z3 = 6 THEN
                    // any?: 尽きたら false
                    EM1.L:Z2 := 0;
                    EM0:Z2 := 2;
                  END_IF;
                  IF EM5:Z3 = 7 THEN
                    // all?: 尽きたら true
                    EM1.L:Z2 := 1;
                    EM0:Z2 := 3;
                  END_IF;
                  IF EM5:Z3 = 8 THEN
                    // none?: 尽きたら true
                    EM1.L:Z2 := 1;
                    EM0:Z2 := 3;
                  END_IF;
                END_IF;
              END_IF;
              EM31:Z9 := EM31:Z9 - 1;
              // 外した段がそのまま戻り先。減らした後なので top_frame_expr ではない
              Z3 := EM31:Z9 * 10 + 396 + Z9;
              EM0:Z9 := EM0:Z3;
              Z5 := EM1:Z3;
              EM32:Z9 := EM2:Z3;
              EM30:Z9 := Z5;
              // IREP テーブルから実行中の irep の情報を写す
              Z1 := Z5 * 8 + EM38:Z9;
              EM33:Z9 := ZF98304:Z1;
              EM10:Z9 := ZF98305:Z1;
              EM34:Z9 := ZF98306:Z1;
              EM35:Z9 := ZF98307:Z1;
              EM11:Z9 := ZF98308:Z1;
            END_IF;
          ELSE
            // R[a] を R[0] へ写す。R[0] は呼んだ側の R[a] と同じ場所なので
            // これで戻り値が呼び出し元から見える位置に入る
            Z1 := EM7:Z9 * 4 + EM32:Z9 + Z9;
            Z2 := 0 + EM32:Z9 + Z9;
            EM1.L:Z2 := EM1.L:Z1;
            EM0:Z2 := EM0:Z1;
            EM31:Z9 := EM31:Z9 - 1;
            // 外した段がそのまま戻り先。減らした後なので top_frame_expr ではない
            Z3 := EM31:Z9 * 10 + 396 + Z9;
            EM0:Z9 := EM0:Z3;
            Z5 := EM1:Z3;
            EM32:Z9 := EM2:Z3;
            EM30:Z9 := Z5;
            // IREP テーブルから実行中の irep の情報を写す
            Z1 := Z5 * 8 + EM38:Z9;
            EM33:Z9 := ZF98304:Z1;
            EM10:Z9 := ZF98305:Z1;
            EM34:Z9 := ZF98306:Z1;
            EM35:Z9 := ZF98307:Z1;
            EM11:Z9 := ZF98308:Z1;
          END_IF;
        END_IF;
      END_IF;

    ELSIF EM6:Z9 = 58 THEN
      // OP_BREAK (B): 反復を打ち切って R[a] を返す
      Z1 := EM0:Z9 + EM33:Z9;
      EM7:Z9 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      EM72:Z9 := 0;
      IF EM31:Z9 = 0 THEN
        // 反復の外での break
        EM1:Z9 := 3;
        EM2:Z9 := 9;
        EXIT;
      END_IF;
      Z3 := (EM31:Z9 - 1) * 10 + 396 + Z9;
      IF EM5:Z3 < 1 THEN
        EM1:Z9 := 3;
        EM2:Z9 := 9;
        EXIT;
      END_IF;
      // break の値を R[0] へ。R[0] は呼んだ側の R[a] と同じ場所
      Z1 := EM7:Z9 * 4 + EM32:Z9 + Z9;
      Z2 := 0 + EM32:Z9 + Z9;
      EM1.L:Z2 := EM1.L:Z1;
      EM0:Z2 := EM0:Z1;
      EM31:Z9 := EM31:Z9 - 1;
      // 外した段がそのまま戻り先。減らした後なので top_frame_expr ではない
      Z3 := EM31:Z9 * 10 + 396 + Z9;
      EM0:Z9 := EM0:Z3;
      Z5 := EM1:Z3;
      EM32:Z9 := EM2:Z3;
      EM30:Z9 := Z5;
      // IREP テーブルから実行中の irep の情報を写す
      Z1 := Z5 * 8 + EM38:Z9;
      EM33:Z9 := ZF98304:Z1;
      EM10:Z9 := ZF98305:Z1;
      EM34:Z9 := ZF98306:Z1;
      EM35:Z9 := ZF98307:Z1;
      EM11:Z9 := ZF98308:Z1;

    ELSIF EM6:Z9 = 60 THEN
      // OP_ADD (B): R[a] = R[a] + R[a+1]
      Z1 := EM0:Z9 + EM33:Z9;
      EM7:Z9 := ZF98304:Z1;
      EM0:Z9 := EM0:Z9 + 1;
      EM72:Z9 := 0;
      Z1 := EM7:Z9 * 4 + EM32:Z9 + Z9;
      Z2 := (EM7:Z9 + 1) * 4 + EM32:Z9 + Z9;
      IF EM0:Z1 = 5 THEN
        IF EM0:Z2 = 5 THEN
          EM1.F:Z1 := EM1.F:Z1 + EM1.F:Z2;
          EM0:Z1 := 5;
        ELSE
          EM1.F:Z1 := EM1.F:Z1 + EM1.L:Z2;
          EM0:Z1 := 5;
        END_IF;
      ELSE
        IF EM0:Z2 = 5 THEN
          EM1.F:Z1 := EM1.L:Z1 + EM1.F:Z2;
          EM0:Z1 := 5;
        ELSE
          IF EM0:Z1 = 7 THEN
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
            Z4 := EM1.L:Z1;
            Z4 := Z4 * 52 + 2012 + Z9;
            EM16.L:Z9 := EM0:Z4;
            Z5 := EM1.L:Z2;
            Z5 := Z5 * 52 + 2012 + Z9;
            EM18.L:Z9 := EM0:Z5;
            // 1 スロットに収まること
            Z6 := EM16.L:Z9 + EM18.L:Z9;
            IF Z6 > 96 THEN
              EM1:Z9 := 3;
              EM2:Z9 := 10;
              EXIT;
            END_IF;
            // 新しいスロットへ左側をワード単位で写す。並びが同じなのでそのまま
            Z3 := EM3677:Z9 * 52 + 2012 + Z9;
            EM0:Z3 := EM16.L:Z9;
            EM45:Z9 := EM16.L:Z9 + 1;
            EM45:Z9 := EM45:Z9 / 2;
            IF EM45:Z9 > 0 THEN
              EM45:Z9 := EM45:Z9 - 1;
              FOR EM42:Z9 := 0 TO EM45:Z9 DO
                Z7 := EM42:Z9 + Z4 + 4;
                Z8 := EM42:Z9 + Z3 + 4;
                EM0:Z8 := EM0:Z7;
              END_FOR;
            END_IF;
            // 右側を継ぎ足す。Z4 を継ぎ足す元にする
            Z4 := Z5;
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
            EM1.L:Z1 := EM3677:Z9;   // スロット番号
            EM0:Z1 := 7;
            // 順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない
            IF EM3677:Z9 = EM39:Z9 THEN
              EM39:Z9 := EM39:Z9 + 1;
            END_IF;
          ELSE
            EM1.L:Z1 := EM1.L:Z1 + EM1.L:Z2;
            EM0:Z1 := 4;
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
