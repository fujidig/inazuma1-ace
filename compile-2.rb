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

def assemble(filename, baseaddr)
  system "arm-none-eabi-as", "-mcpu=arm946e-s",
        "-o", "#{filename}.o", "#{filename}.s"
  abort "failed as" if $?.exitstatus != 0
  system "arm-none-eabi-objcopy", "-O", "binary", "-j", ".text.main", "#{filename}.o", "#{filename}.bin"
  abort "failed objcopy" if $?.exitstatus != 0
  data = File.binread("#{filename}.bin")
  system "arm-none-eabi-objdump", "-b", "binary", "-m", "arm", "--adjust-vma=#{baseaddr}", "-D", "#{filename}.bin", {1 => "#{filename}.dis.txt"}
  data
end
savedata = File.binread("inazuma1.base.SaveRAM")

data = "
    58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58 58
    59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59 59
    59 59 59 59
".scan(/[0-9A-Fa-f]{2}/).map{|x| x.to_i(16).chr }.join

BASE_ADDR = 0x0228ec8c

bin2 = assemble("main-2", BASE_ADDR + 3 * 0x20 + 32 + 36 + 4 + 4)
bin3 = assemble("main-3", 0)
bin4 = assemble("main-4", 0)
bin5 = assemble("main-5", 0)
data += [BASE_ADDR + 3 * 0x20 + 32 + 36 + 4 + 4, 0x00000000].pack("V*")
data += bin2
savedata[0x4d48 + 3 * 0x20, data.length] = data
File.binwrite "inazuma1.SaveRAM", savedata
RepairSaveramCrc.repair_saveram_crc "inazuma1.SaveRAM", output: "inazuma1.SaveRAM"
