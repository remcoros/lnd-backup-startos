import { compat } from "../deps.ts";

export const [getConfig, setConfigMatcher] = compat.getConfigAndMatcher({
  smb_path: {
    type: "string",
    name: "Samba (SMB) share",
    description: "Path on the Samba share to store backups in",
    nullable: false,
    copyable: true,
    pattern: "^\/\/[A-Za-z0-9._-]+\/[A-Za-z0-9$()'._ -]+(?:\/[A-Za-z0-9$()'._ -]+)*\/?$",
    "pattern-description": "samba share path (e.g., //server/share)",
    placeholder: "//server/share",
    default: "",
  },
  smb_user: {
    type: "string",
    name: "Username",
    description: "Username of the Samba share",
    nullable: false,
    pattern: ".*",
    "pattern-description": "",
    copyable: true,
    placeholder: "",
    default: "",
  },
  smb_password: {
    type: "string",
    name: "Password",
    description: "Password of the Samba share",
    nullable: false,
    pattern: ".*",
    "pattern-description": "",
    copyable: true,
    placeholder: "",
    default: "",
    masked: true,
  },
});

export type Config = typeof setConfigMatcher._TYPE;
