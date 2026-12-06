# frozen_string_literal: true

module BLZ
  class FormatError < ArgumentError; end
  class CompressionError < ArgumentError; end

  # バイナリ文字列をBLZ形式で圧縮する。
  #
  # @param input [String] 圧縮するバイナリ文字列
  # @return [String] BLZ圧縮後のバイナリ文字列（Encoding::ASCII_8BIT）
  # @raise [CompressionError] BLZのフッタを含めて入力以下のサイズに収まる
  #   圧縮表現を作れない場合
  #
  # input自体は変更しない。
  def self.compress(input)
    unless input.is_a?(String)
      raise TypeError, "input must be a String"
    end

    data = input.dup.force_encoding(Encoding::BINARY)
    input_size = data.bytesize

    # BLZは末尾から先頭へ展開するLZ形式なので、入力を反転して通常の
    # 前向きLZ探索として扱う。辞書参照の長さは3..18、距離は3..4098。
    reversed = data.reverse
    # 値は [位置の配列, 有効範囲の先頭添字]。4098バイトの探索窓から
    # 外れた候補を捨て、入力サイズに比例して辞書が肥大しないようにする。
    positions = {}
    items = []
    position = 0
    payload_size = 0
    best = nil
    greatest_saving = -1

    while position < input_size
      match_length = 0
      match_distance = 0
      maximum_length = [18, input_size - position].min

      if maximum_length >= 3
        key =
          (reversed.getbyte(position) << 16) |
          (reversed.getbyte(position + 1) << 8) |
          reversed.getbyte(position + 2)
        bucket = positions[key]
        oldest_position = position - 4098

        if bucket
          candidates, first_candidate = bucket
          (candidates.length - 1).downto(first_candidate) do |index|
            candidate = candidates[index]
            break if candidate < oldest_position

            distance = position - candidate
            next if distance < 3

            length = 3
            while length < maximum_length &&
                  reversed.getbyte(candidate + length) ==
                    reversed.getbyte(position + length)
              length += 1
            end

            if length > match_length
              match_length = length
              match_distance = distance
              break if length == maximum_length
            end
          end
        end
      end

      if match_length >= 3
        token = ((match_length - 3) << 12) | (match_distance - 3)
        items << (0x10000 | token)
        consumed = match_length
        payload_size += 2
      else
        items << reversed.getbyte(position)
        consumed = 1
        payload_size += 1
      end

      # 辞書参照で飛ばした位置も、以降の探索では辞書に含まれる。
      position.upto(position + consumed - 1) do |dictionary_position|
        break if dictionary_position + 2 >= input_size

        key =
          (reversed.getbyte(dictionary_position) << 16) |
          (reversed.getbyte(dictionary_position + 1) << 8) |
          reversed.getbyte(dictionary_position + 2)
        bucket = positions[key] ||= [[], 0]
        bucket[0] << dictionary_position

        expired_position = dictionary_position - 4099
        next if expired_position.negative?

        expired_key =
          (reversed.getbyte(expired_position) << 16) |
          (reversed.getbyte(expired_position + 1) << 8) |
          reversed.getbyte(expired_position + 2)
        expired_bucket = positions[expired_key]
        next unless expired_bucket

        expired_candidates, first_candidate = expired_bucket
        if expired_candidates[first_candidate] == expired_position
          first_candidate += 1
          if first_candidate == expired_candidates.length
            positions.delete(expired_key)
          elsif first_candidate > 1024 &&
                first_candidate * 2 > expired_candidates.length
            expired_bucket[0] = expired_candidates.drop(first_candidate)
            expired_bucket[1] = 0
          else
            expired_bucket[1] = first_candidate
          end
        end
      end

      position += consumed

      # 8項目ごとに1バイトのフラグが付く。
      stream_size = payload_size + ((items.length + 7) / 8)
      saving = position - stream_size

      # 展開中に出力が未読の圧縮ストリームを上書きしない境界だけを
      # 候補にする。そのためには、ここまでの節約量が過去最大であればよい。
      safe_boundary = saving >= greatest_saving
      greatest_saving = saving if saving > greatest_saving
      next unless safe_boundary

      prefix_size = input_size - position
      padding_size = (-(prefix_size + stream_size)) & 3
      footer_size = 8 + padding_size
      compressed_size = stream_size + footer_size
      output_size = prefix_size + compressed_size
      extra_size = input_size - output_size

      next if extra_size.negative?
      next if compressed_size > 0x00ff_ffff
      next if extra_size > 0xffff_ffff

      candidate = {
        item_count: items.length,
        prefix_size: prefix_size,
        padding_size: padding_size,
        output_size: output_size
      }
      best = candidate if best.nil? || output_size < best[:output_size]
    end

    unless best
      raise CompressionError,
            "入力をBLZ形式で圧縮してもフッタ分だけ小さくできません"
    end

    selected_items = items.first(best[:item_count])
    stream = +"".b

    # 展開器はフラグと項目を後方から読むため、グループとグループ内の
    # 項目をそれぞれ逆順で配置する（2バイトトークン内の順序は保つ）。
    selected_items.each_slice(8).to_a.reverse_each do |group|
      group.reverse_each do |item|
        if item >= 0x10000
          stream << [item & 0xffff].pack("v")
        else
          stream << item
        end
      end

      flags = 0
      group.each_with_index do |item, index|
        flags |= 1 << (7 - index) if item >= 0x10000
      end
      stream << flags
    end

    prefix = data.byteslice(0, best[:prefix_size])
    padding = "\xff".b * best[:padding_size]
    footer_size = 8 + best[:padding_size]
    compressed_size = stream.bytesize + footer_size
    footer_word = (footer_size << 24) | compressed_size
    output_size = prefix.bytesize + compressed_size
    extra_size = input_size - output_size

    prefix + stream + padding + [footer_word, extra_size].pack("V2")
  end

  # BLZ形式のバイナリ文字列を展開する。
  #
  # @param input [String] BLZ圧縮されたバイナリ文字列
  # @return [String] 展開後のバイナリ文字列（Encoding::ASCII_8BIT）
  #
  # input自体は変更しない。
  def self.decompress(input)
    unless input.is_a?(String)
      raise TypeError, "input must be a String"
    end

    input_size = input.bytesize

    if input_size < 8
      raise FormatError, "BLZデータが8バイトのフッタより短いです"
    end

    # 末尾8バイト：
    #
    #   [end - 8, 4]
    #     上位8ビット  : フッタ長
    #     下位24ビット : 圧縮領域長
    #
    #   [end - 4, 4]
    #     展開によって増えるバイト数
    #
    # いずれもリトルエンディアン。
    footer_word = input.byteslice(input_size - 8, 4).unpack1("V")
    extra_size = input.byteslice(input_size - 4, 4).unpack1("V")

    footer_size     = footer_word >> 24
    compressed_size = footer_word & 0x00ff_ffff

    unless footer_size.between?(8, input_size)
      raise FormatError, "不正なフッタ長です: #{footer_size}"
    end

    unless compressed_size.between?(footer_size, input_size)
      raise FormatError, "不正な圧縮領域長です: #{compressed_size}"
    end

    # srcは「次に後方から読む位置」の1バイト後ろを指す。
    src_begin = input_size - compressed_size
    src       = input_size - footer_size

    # dstも「次に後方へ書く位置」の1バイト後ろを指す。
    dst = input_size + extra_size

    # 入力を破壊しないよう、複製した文字列上でin-place展開を再現する。
    output = input.dup.force_encoding(Encoding::BINARY)
    output << ("\x00".b * extra_size)

    while src > src_begin
      # 1バイトのフラグを後方から読む。
      src -= 1
      flags = output.getbyte(src)

      8.times do
        break if src <= src_begin

        if (flags & 0x80).zero?
          # フラグ0: リテラル1バイト
          if src - 1 < src_begin
            raise FormatError, "リテラルが圧縮領域の境界を越えています"
          end

          if dst <= src_begin
            raise FormatError, "展開データが指定サイズを超えています"
          end

          src -= 1
          dst -= 1

          output.setbyte(dst, output.getbyte(src))
        else
          # フラグ1: 2バイトの辞書参照
          if src - 2 < src_begin
            raise FormatError, "辞書参照が圧縮領域の境界を越えています"
          end

          src -= 2

          # メモリ上ではリトルエンディアン。
          #
          #   上位4ビット: コピー長 - 3
          #   下位12ビット: コピー距離 - 3
          token =
            output.getbyte(src) |
            (output.getbyte(src + 1) << 8)

          length   = (token >> 12) + 3
          distance = (token & 0x0fff) + 3

          length.times do
            if dst <= src_begin
              raise FormatError, "展開データが指定サイズを超えています"
            end

            dst -= 1
            copy_from = dst + distance

            unless copy_from.between?(0, output.bytesize - 1)
              raise FormatError, "辞書参照が展開バッファの外を指しています"
            end

            # 1バイトずつ処理することで、重なった辞書参照にも対応する。
            output.setbyte(dst, output.getbyte(copy_from))
          end
        end

        flags = (flags << 1) & 0xff
      end
    end

    # 正常なBLZデータなら、展開終了位置は圧縮領域の先頭と一致する。
    unless dst == src_begin
      raise FormatError,
            "展開サイズが一致しません: 終了位置=#{dst}, 期待値=#{src_begin}"
    end

    output
  end
end

if $0 == __FILE__
  compressed = [
    # 圧縮ストリーム
    0x00, 0x60,
    0x00, 0xF0,
    0x41, 0x42, 0x43,
    0x18,

    # footer_word = 0x08000010
    # footer_size = 8, compressed_size = 16
    0x10, 0x00, 0x00, 0x08,

    # extra_size = 14
    0x0E, 0x00, 0x00, 0x00
  ].pack("C*")

  result = BLZ.decompress(compressed)

  p result
  # => "ABCABCABCABCABCABCABCABCABCABC"

  p result == ("ABC" * 10)
end
