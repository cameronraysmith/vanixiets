// A software stand-in for age-plugin-yubikey, for the package's test only: its
// identity data is an X25519 secret key, so sops loads an AGE-PLUGIN-YUBIKEY-1
// stub from SOPS_AGE_KEY_FILE and decrypts through the plugin protocol with no
// hardware. `age-plugin-yubikey --stub` reads an AGE-SECRET-KEY-1 line on
// stdin and prints the stub that stands for it.
package main

import (
	"bufio"
	"fmt"
	"os"
	"strings"

	"filippo.io/age"
	"filippo.io/age/internal/bech32"
	"filippo.io/age/plugin"
)

func main() {
	if len(os.Args) == 2 && os.Args[1] == "--stub" {
		line, err := bufio.NewReader(os.Stdin).ReadString('\n')
		if err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
		_, data, err := bech32.Decode(strings.TrimSpace(line))
		if err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
		fmt.Println(plugin.EncodeIdentity("yubikey", data))
		return
	}
	p, err := plugin.New("yubikey")
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	p.HandleIdentity(func(data []byte) (age.Identity, error) {
		s, err := bech32.Encode("AGE-SECRET-KEY-", data)
		if err != nil {
			return nil, err
		}
		return age.ParseX25519Identity(s)
	})
	os.Exit(p.Main())
}
