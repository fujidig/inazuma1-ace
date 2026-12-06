require_relative "blz"
require_relative "repair_saveram_crc"

Cpu = Struct.new(:name, :exe_start, :exe_addr, :exe_size,
                 :overlay_off, :overlay_size)

def read_u32(f, ofs)
  f.seek ofs
  f.read(4).unpack("V")[0]
end

def read_u32_list(f, ofs, len)
  f.seek ofs
  f.read(4 * len).unpack("V*")
end

def read_cstr(f, ofs, len)
  f.seek ofs
  f.read(len).unpack("Z*")[0]
end

def read(f, ofs, bytes)
  f.seek ofs
  f.read(bytes)
end

def process_cpu(f, cpu)
  bin = read(f, cpu.exe_start, cpu.exe_size)
end

savedata = File.binread("inazuma1.base.SaveRAM")
data = "
    58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58
    59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59
    59 59 59 59
".scan(/[0-9A-Fa-f]{2}/).map{|x| x.to_i(16).chr }.join

cpu9 = cpu7 = arm9 = arm7 = nil
File.open("ds_bios_firmware_sender_tiny.nds", "rb") do |nds|

    cpu9 = Cpu.new("arm9", read_u32(nds, 0x20), read_u32(nds, 0x28),
                read_u32(nds, 0x2c), read_u32(nds, 0x50), read_u32(nds, 0x54))
    cpu7 = Cpu.new("arm7", read_u32(nds, 0x30), read_u32(nds, 0x38),
                read_u32(nds, 0x3c), read_u32(nds, 0x58), read_u32(nds, 0x5c))

    arm9 = process_cpu(nds, cpu9)
    arm7 = process_cpu(nds, cpu7)
end

arm9_compressed = BLZ.compress(arm9)
arm7_compressed = BLZ.compress(arm7)

arm9_diff = arm9.size - arm9_compressed.size
arm7_diff = arm7.size - arm7_compressed.size

arm9_crc = RepairSaveramCrc.game_crc32(arm9)
arm7_crc = RepairSaveramCrc.game_crc32(arm7)

system "arm-none-eabi-as", "-mcpu=arm946e-s",
       "--defsym", "ARM9_COPY_LEN=#{arm9.size}",
       "--defsym", "ARM9_DIFF=#{arm9_diff}",
       "--defsym", "ARM9_CRC=#{arm9_crc}",
       "--defsym", "ARM7_COPY_LEN=#{arm7.size}",
       "--defsym", "ARM7_DIFF=#{arm7_diff}",
       "--defsym", "ARM7_CRC=#{arm7_crc}",
       "-o", "main.o", "main.s"
abort "failed as" if $?.exitstatus != 0
system "arm-none-eabi-objcopy", "-O", "binary", "-j", ".text.main", "main.o", "main.bin"
abort "failed objcopy" if $?.exitstatus != 0

BASE_ADDR = 0x0228ec8c


bin = File.binread("main.bin")

data += [BASE_ADDR + 3 * 0x20 + 32 + 36 + 4].pack("V")
data += bin
savedata[0x4d48 + 3 * 0x20, data.length] = data
savedata[0x40 + 1 * 0x5540 + 0x80, arm9_compressed.length] = arm9_compressed
savedata[0x40 + 2 * 0x5540 + 0x80, arm7_compressed.length] = arm7_compressed
File.binwrite "inazuma1.SaveRAM", savedata

File.binwrite "tmp.bin", data
system "arm-none-eabi-objdump", "-b", "binary", "-m", "arm", "--adjust-vma=#{BASE_ADDR + 3 * 0x20}", "-D", "tmp.bin", {1 => "tmp.txt"}

RepairSaveramCrc.repair_saveram_crc "inazuma1.SaveRAM", output: "inazuma1.SaveRAM"