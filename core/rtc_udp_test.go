package core

import (
	"encoding/binary"
	"encoding/json"
	"sync/atomic"
	"testing"

	"github.com/metacubex/mihomo/constant"
)

type rtcTestPacket struct {
	constant.UDPPacket
	data  []byte
	drops int
}

func (p *rtcTestPacket) Data() []byte { return p.data }
func (p *rtcTestPacket) Drop()        { p.drops++ }

type rtcTestTunnel struct {
	constant.Tunnel
	forwarded int
}

func (t *rtcTestTunnel) HandleUDPPacket(constant.UDPPacket, *constant.Metadata) {
	t.forwarded++
}

func TestRTCIngress(t *testing.T) {
	var block atomic.Bool
	base := new(rtcTestTunnel)
	ingress := desktopIngress{Tunnel: base, block: &block}
	for _, tc := range []struct {
		name    string
		enabled bool
		method  uint16
		port    uint16
		blocked bool
	}{
		{"before", false, 1, 3478, false},
		{"binding", true, 1, 19302, true},
		{"turn allocation", true, 3, 443, true},
		{"unusual port", true, 1, 54321, true},
		{"not stun", true, 0x8001, 3478, false},
		{"cancelled", false, 1, 19302, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			block.Store(tc.enabled)
			packet := &rtcTestPacket{data: make([]byte, 24)}
			binary.BigEndian.PutUint16(packet.data, tc.method)
			binary.BigEndian.PutUint16(packet.data[2:], 4)
			binary.BigEndian.PutUint32(packet.data[4:], 0x2112a442)
			base.forwarded = 0
			ingress.HandleUDPPacket(packet, &constant.Metadata{DstPort: tc.port})
			if (packet.drops == 1) != tc.blocked || packet.drops+base.forwarded != 1 {
				t.Fatalf("drops=%d forwarded=%d", packet.drops, base.forwarded)
			}
		})
	}
	for _, payload := range [][]byte{nil, make([]byte, 12), make([]byte, 20), {0, 1, 0, 8, 0x21, 0x12, 0xa4, 0x42, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}} {
		if isSTUN(payload) {
			t.Fatalf("blocked unrelated or truncated packet: %x", payload)
		}
	}
}

func TestRTCBlockReadback(t *testing.T) {
	defer blockWebRTCUDP.Store(blockWebRTCUDP.Load())
	for _, enabled := range []bool{true, false} {
		blockWebRTCUDP.Store(enabled)
		frame := handleMethodCall(&MethodCall{ID: "rtc", Method: configWebRtcUdpBlockedMethod})
		var envelope MethodResponse
		if err := json.Unmarshal(frame, &envelope); err != nil || envelope.Error != nil || envelope.Result != enabled {
			t.Fatalf("wanted block state %v, response %s", enabled, frame)
		}
	}
}
