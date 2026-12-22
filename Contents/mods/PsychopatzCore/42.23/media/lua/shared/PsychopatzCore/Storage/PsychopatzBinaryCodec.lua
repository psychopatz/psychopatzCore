-- Public facade for the PZS1 (format v2) bulk-chunked binary shard codec.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Storage = PsychopatzCore.Storage or {}

local BinaryWriter = require "PsychopatzCore/Storage/PsychopatzBinaryWriter"
local BinaryReader = require "PsychopatzCore/Storage/PsychopatzBinaryReader"

local BinaryCodec = {
    MAGIC = 1348096817, -- 0x505A5331 ("PZS1")
    FORMAT_VERSION = 2,
    HEADER_BYTES = 28,
    BULK_CHUNK_BYTES = 24576,
    FLAG_LOCAL_STRINGS = 1,
    FLAG_WORLD_CATALOG = 2,
    SECTION_STRINGS = 0,
}

function BinaryCodec.newShardWriter(options)
    return BinaryWriter.new(BinaryCodec, options)
end

function BinaryCodec.peekHeader(stream)
    return BinaryReader.peekHeader(BinaryCodec, stream)
end

function BinaryCodec.newShardReader(stream)
    return BinaryReader.new(BinaryCodec, stream)
end

PsychopatzCore.Storage.BinaryCodec = BinaryCodec
return BinaryCodec
