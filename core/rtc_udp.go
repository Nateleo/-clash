package core

import (
	"encoding/binary"
	"sync/atomic"

	"github.com/metacubex/mihomo/constant"
)

var blockWebRTCUDP atomic.Bool

type desktopIngress struct {
	constant.Tunnel
	block *atomic.Bool
}

// ICE connectivity checks and TURN allocations use the RFC 8489 header even on nonstandard ports.
func isSTUN(data []byte) bool {
	return len(data) >= 20 && data[0]&0xc0 == 0 &&
		binary.BigEndian.Uint32(data[4:8]) == 0x2112a442 &&
		len(data)%4 == 0 && int(binary.BigEndian.Uint16(data[2:4])) == len(data)-20
}

func (i desktopIngress) HandleUDPPacket(packet constant.UDPPacket, metadata *constant.Metadata) {
	if i.block.Load() && isSTUN(packet.Data()) {
		packet.Drop()
		return
	}
	i.Tunnel.HandleUDPPacket(packet, metadata)
}
