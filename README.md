# JOTP

JOTP (Jancee’s OTP) generates two-step verification codes in Chrome. It is based on [Authenticator Extension v8.0.2](https://github.com/Authenticator-Extension/Authenticator/releases/tag/v8.0.2) and is distributed under the [MIT license](LICENSE).

JOTP supports OTP generation, QR scanning, backup files, password protection and Chrome’s Browser Data Sync.

## Build Setup

```bash
npm ci
npm run chrome
```

Load the generated `chrome/` directory as an unpacked extension. Use `npm run chrome:store` for the production build with third-party license notices. The upload ZIP should contain the files inside `chrome/` with `manifest.json` at the root.

Note that Windows users should download a tool like [Git Bash](https://git-scm.com/download/win) or [Cygwin](http://cygwin.com/) to build.

## Acknowledgment

We would like to extend our heartfelt thanks to Laurent, the Chief Information Security Officer (CISO) of the University of Luxembourg, for the invaluable support and contribution to this project. During the development process, the CISO team provided critical security recommendations that helped us identify and address potential vulnerabilities, significantly enhancing the security and reliability of the project.

We especially want to acknowledge the University of Luxembourg's information security team for their selfless contribution, which not only facilitated the progress of this project but also had a positive impact on the broader open-source community. We recognize that the success of open-source software depends heavily on collaboration and support from various stakeholders, and the involvement of the University of Luxembourg has allowed us to offer a more secure and dependable product to a wider audience.

We understand that while open-source software is free, maintaining and improving these projects requires significant resources. The University of Luxembourg’s information security team has demonstrated their strong commitment to the open-source community, contributing not just within their university but to users and developers globally. We hope this acknowledgment will help them continue to secure the support and resources necessary to further advance open-source initiatives.

Once again, we express our sincere gratitude to the University of Luxembourg's CISO team for their valuable advice and assistance.
