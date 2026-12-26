#!/bin/bash
# Create directories required by SFTP test scenarios
mkdir -p /home/test_user/uploads
mkdir -p /home/test_user/deploy/config
mkdir -p /home/test_user/deploy/scripts
mkdir -p /etc/myapp

chown test_user:test_user /home/test_user
chown -R test_user:test_user /home/test_user/uploads /home/test_user/deploy
chmod 777 /etc/myapp

# Generate an ephemeral ED25519 keypair for key-based and agent-based auth
# testing if not already present, and install its public key in authorized_keys.
# LinuxServer's openssh-server uses /config as the user's home directory
# for sshd, so authorized_keys must live at /config/.ssh/ for pubkey auth.
KEY_PATH="/key-auth/test_key"
if [ ! -f "$KEY_PATH" ]; then
  rm -f "$KEY_PATH" "${KEY_PATH}.pub"
  ssh-keygen -t ed25519 -N "" -C "test-scenario-key" -f "$KEY_PATH" -q
  chown --reference=/key-auth/server.toml "$KEY_PATH" "${KEY_PATH}.pub" 2>/dev/null || true
  chmod 600 "$KEY_PATH"
fi

mkdir -p /config/.ssh
ssh-keygen -y -f "$KEY_PATH" > /config/.ssh/authorized_keys
chown -R test_user:test_user /config/.ssh
chmod 700 /config/.ssh
chmod 600 /config/.ssh/authorized_keys

# Add KEX algorithms compatible with libssh2 (used by ssh2 Rust crate).
# OpenSSH 10+ drops older algorithms by default; libssh2 needs them.
SSHD_CONF="/config/sshd/sshd_config"
if ! grep -q '^KexAlgorithms' "$SSHD_CONF" 2>/dev/null; then
  echo 'KexAlgorithms curve25519-sha256,curve25519-sha256@libssh.org,ecdh-sha2-nistp256,ecdh-sha2-nistp384,ecdh-sha2-nistp521,diffie-hellman-group14-sha256,diffie-hellman-group16-sha512,diffie-hellman-group18-sha512' >> "$SSHD_CONF"
fi
if ! grep -q '^PubkeyAuthentication' "$SSHD_CONF" 2>/dev/null; then
  echo 'PubkeyAuthentication yes' >> "$SSHD_CONF"
fi
