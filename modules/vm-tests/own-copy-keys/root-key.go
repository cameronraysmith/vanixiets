// A software key of the kind a YubiKey root key is, age1tagpq1, for the restore
// test only. `age-plugin-softroot --new SEED` prints its identity and its
// recipient; age runs the plugin to decrypt with that identity.
package main

import (
	"fmt"
	"log"
	"os"

	"filippo.io/age"
	"filippo.io/age/plugin"
	"filippo.io/age/tag/internal/tagtest"
)

func main() {
	if len(os.Args) == 3 && os.Args[1] == "--new" {
		fmt.Println(plugin.EncodeIdentity("softroot", []byte(os.Args[2])))
		fmt.Println(tagtest.NewHybridIdentity(os.Args[2]).Recipient())
		return
	}
	p, err := plugin.New("softroot")
	if err != nil {
		log.Fatal(err)
	}
	p.HandleIdentity(func(seed []byte) (age.Identity, error) {
		return tagtest.NewHybridIdentity(string(seed)), nil
	})
	os.Exit(p.Main())
}
