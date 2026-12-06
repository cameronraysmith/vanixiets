{
  flake.secretRotation.datedBatches.post-quantum-readers = {
    date = null;
    description = "Move every secret file to post-quantum readers and replace every value a classical reader could read";
    sources = [
      "age README, Post-quantum keys: https://github.com/FiloSottile/age/blob/main/README.md"
      "age(1) manual page, POST-QUANTUM SECURITY: https://github.com/FiloSottile/age/blob/main/doc/age.1.ronn"
      "NIST IR 8547, Transition to Post-Quantum Cryptography Standards: https://csrc.nist.gov/pubs/ir/8547/final"
      "NSA, NSA Advises Immediate Transition to Post-Quantum Cryptography to Protect National Security Systems (2 December 2026): https://www.nsa.gov/Press-Room/Press-Releases-Statements/Press-Release-View/Article/4662430/NSA-advises-immediate-transition-to-post-quantum-cryptography-to-protect-nation/"
    ];
    retiresReaderTypes = [
      "x25519"
      "x25519-from-ssh"
    ];
    reencryptions = [ ];
    enforced = false;
  };
}
