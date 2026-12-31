import 'dart:async';

import 'package:flutter/material.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/features/auth/account_picker.dart';
import 'package:linyu/features/auth/auth_layout.dart';
import 'package:linyu/features/auth/endpoint.dart';
import 'package:linyu/features/auth/paper_widgets.dart';
import 'package:linyu/features/auth/startup.dart';
import 'package:linyu/im/session.dart';
import 'package:linyu/ui/components.dart';

enum _Step {
  login('欢迎回来', '使用林语号和密码登录', '登录'),
  register('注册账号', '使用电子邮箱注册林语', '下一步'),
  create('设置账号', '密码为 8–20 位，包含字母、数字和特殊字符', '注册并登录'),
  forgot('找回密码', '验证账号绑定的电子邮箱', '下一步'),
  reset('重设密码', '密码为 8–20 位，包含字母、数字和特殊字符', '确认重设'),
  done('密码已重设', '请使用新密码登录', '返回登录'),
  server('服务器设置', '连接默认或自建服务', '保存');

  const _Step(this.title, this.subtitle, this.submit);
  final String title, subtitle, submit;
}

class Login extends StatefulWidget {
  const Login({
    super.key,
    required this.origin,
    required this.hint,
    required this.make,
    required this.onLogin,
    this.onSaveOrigin,
    this.recentAccounts = const [],
    this.onForget,
  });
  final String origin;
  final String? hint;
  final LiveSession Function(String) make;
  final Future<void> Function(LiveSession) onLogin;
  final Future<List<String>> Function(String)? onSaveOrigin;
  final List<String> recentAccounts;
  final Future<void> Function(String)? onForget;
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  late List<String> recent = widget.recentAccounts;
  late final account = TextEditingController(text: recent.firstOrNull);
  final newAccount = TextEditingController(),
      pwd = TextEditingController(),
      confirm = TextEditingController(),
      email = TextEditingController(),
      code = TextEditingController(),
      address = TextEditingController();

  final accountFocus = FocusNode();
  final passwordFocus = FocusNode();
  final confirmFocus = FocusNode();
  final codeFocus = FocusNode();
  int passwordRevision = 0;

  late String origin = widget.origin;
  late String? error = widget.hint;
  _Step step = _Step.login;
  bool busy = false, agreed = false;
  bool sendingCode = false;
  // Only remember when an email was sent. Codes and passwords stay in their fields.
  final sentAt = <(_Step, String), DateTime>{};
  (_Step, String) get delivery => (step, email.text.trim().toLowerCase());
  Timer? timer;
  int seconds = 0;

  bool get login => step == _Step.login;
  bool get verify => step == _Step.register || step == _Step.forgot;
  bool get setup => step == _Step.create || step == _Step.reset;
  bool get terms => login || step == _Step.register;
  bool get sameEmail => sentAt.containsKey(delivery);
  bool get cooling => seconds > 0 && sameEmail;

  @override
  void dispose() {
    timer?.cancel();
    accountFocus.dispose();
    passwordFocus.dispose();
    confirmFocus.dispose();
    codeFocus.dispose();
    for (final field in [account, newAccount, pwd, confirm, email, code, address]) {
      field.dispose();
    }
    super.dispose();
  }

  void go(_Step next) {
    FocusManager.instance.primaryFocus?.unfocus();
    timer?.cancel();
    setState(() {
      if (login || next == _Step.login) {
        newAccount.clear();
        email.clear();
        code.clear();
        seconds = 0;
        sendingCode = false;
        agreed = false;
      }
      if (next == _Step.server) address.text = origin;
      pwd.clear();
      confirm.clear();
      step = next;
      if (verify) updateCooldown();
      error = null;
    });
  }

  void back() {
    if (busy || sendingCode) return;
    go(switch (step) {
      _Step.create => _Step.register,
      _Step.reset => _Step.forgot,
      _ => _Step.login,
    });
  }

  void clearError() {
    if (error != null) setState(() => error = null);
  }

  void selectAccount(String name) {
    if (account.text != name || name.isEmpty) {
      pwd.clear();
      passwordRevision++;
      agreed = false;
    }
    account.value = TextEditingValue(
      text: name,
      selection: TextSelection.collapsed(offset: name.length),
    );
    error = null;
  }

  Future<void> switchAccount() async {
    FocusScope.of(context).unfocus();
    final name = await pickAccount(
      context,
      accounts: recent,
      current: account.text.trim(),
      forget: (item) async {
        await widget.onForget!(item);
        if (!mounted) return;
        setState(() {
          recent = recent.where((a) => a != item).toList();
          if (account.text.trim() == item) selectAccount(recent.firstOrNull ?? '');
        });
      },
    );
    if (!mounted || name == null) return;
    setState(() => selectAccount(name));
    (name.isEmpty ? accountFocus : passwordFocus).requestFocus();
  }

  void require(bool ok, String message) {
    if (!ok) throw ServiceError(message);
  }

  void updateCooldown() {
    timer?.cancel();
    final sent = sentAt[delivery];
    if (sent == null) {
      seconds = 0;
      return;
    }
    final deadline = sent.add(const Duration(minutes: 1));
    int remaining() =>
        (deadline.difference(DateTime.now()).inMilliseconds / 1000).ceil().clamp(0, 60);
    seconds = remaining();
    if (seconds == 0) return;
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      setState(() => seconds = remaining());
      if (seconds == 0) t.cancel();
    });
  }

  Future<void> submit({bool sendCode = false}) async {
    if (busy || sendingCode || (sendCode && cooling)) return;
    LiveSession? client;
    final target = email.text.trim();
    final requested = delivery;
    try {
      if (step == _Step.server) {
        final url = originOf(address.text);
        FocusManager.instance.primaryFocus?.unfocus();
        setState(() => busy = true);
        final saved = await widget.onSaveOrigin?.call(url);
        if (!mounted) return;
        if (url != origin) {
          recent = saved ?? const [];
          selectAccount(recent.firstOrNull ?? '');
          sentAt.clear();
        }
        origin = url;
        go(_Step.login);
        context.toast('服务器设置已保存');
        return;
      }
      if (step == _Step.done) return go(_Step.login);
      if (login) {
        final missingAccount = account.text.trim().isEmpty;
        require(!missingAccount || pwd.text.isNotEmpty, '请输入林语号和密码');
        require(!missingAccount, '请输入林语号');
        require(pwd.text.isNotEmpty, '请输入密码');
      }
      if (verify) {
        require(RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(target), '请输入正确的电子邮箱地址');
        if (!sendCode) {
          require(sameEmail, '请先获取邮箱验证码');
          require(code.text.length == 6, '请输入 6 位验证码');
        }
      }
      if (!sendCode && terms) require(agreed, '请先阅读并同意用户协议和隐私政策');
      if (verify && !sendCode) {
        // The server consumes the code only in the final registration/reset request.
        go(step == _Step.register ? _Step.create : _Step.reset);
        return;
      }
      if (step == _Step.create) {
        require(
          RegExp(r'^[a-zA-Z][a-zA-Z0-9_-]{3,19}$').hasMatch(newAccount.text.trim()),
          '林语号限 4–20 位，以字母开头，可包含数字、下划线和短横线',
        );
      }
      if (setup) {
        final password = pwd.text;
        require(
          password.length >= 8 &&
              password.length <= 20 &&
              RegExp('[a-zA-Z]').hasMatch(password) &&
              RegExp('[0-9]').hasMatch(password) &&
              RegExp('[^a-zA-Z0-9]').hasMatch(password),
          '密码须为 8–20 位，包含字母、数字和特殊字符',
        );
        require(password == confirm.text, '两次输入的密码不一致');
      }
      setState(() {
        busy = !sendCode;
        sendingCode = sendCode;
        error = null;
      });
      client = widget.make(origin);
      if (sendCode) {
        final path = step == _Step.register ? 'register' : 'password';
        await client.post('auth/v1/$path/email/code', {'email': target});
        if (mounted) {
          sentAt[requested] = DateTime.now();
          if (delivery == requested) {
            code.clear();
            updateCooldown();
            codeFocus.requestFocus();
          }
        }
        return;
      }
      FocusManager.instance.primaryFocus?.unfocus();
      if (setup) {
        final create = step == _Step.create;
        await client.post(create ? 'auth/v1/register/email' : 'auth/v1/password/reset', {
          'email': target,
          'code': code.text.trim(),
          'password': pwd.text,
          'confirmPassword': confirm.text,
          if (create) 'account': newAccount.text.trim(),
        });
        if (!mounted) return;
        if (!create) {
          go(_Step.done);
          return;
        }
        // If automatic login fails, never resubmit an already-created account.
        account.text = newAccount.text.trim();
        final secret = pwd.text;
        go(_Step.login);
        await client.login(account.text, secret);
      } else {
        await client.login(account.text.trim(), pwd.text);
      }
      if (!mounted) return;
      await widget.onLogin(client);
      client = null;
    } on Object catch (e) {
      if (!mounted) return;
      if (sendCode && delivery != requested) return;
      final message = problem(e);
      if (setup && (message.contains('验证码') || message.toLowerCase().contains('code-expire'))) {
        go(step == _Step.create ? _Step.register : _Step.forgot);
        code.clear();
      }
      setState(() => error = message);
    } finally {
      client?.close();
      if (mounted && (busy || sendingCode)) {
        setState(() {
          busy = false;
          sendingCode = false;
        });
      }
    }
  }

  Widget link(String text, VoidCallback onTap) => InkWell(
    onTap: busy || sendingCode ? null : onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
      child: label(text, size: 14, color: context.c.link),
    ),
  );

  Widget header() {
    final c = context.c;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          if (login) ...[
            const Spacer(),
            tool(
              context,
              'settings',
              '服务器设置',
              busy ? null : () => go(_Step.server),
              size: 21,
              color: c.icon,
            ),
            gap(14),
          ] else ...[
            gap(8),
            tool(context, 'left-arrow', '返回', busy || sendingCode ? null : back, color: c.icon),
            const Spacer(),
          ],
        ],
      ),
    );
  }

  List<Widget> fields() {
    final c = context.c;
    final enabled = !busy;
    if (step == _Step.server) {
      return [
        PaperField(
          address,
          '服务地址',
          'https://',
          enabled: enabled,
          type: TextInputType.url,
          onSubmit: submit,
          onChanged: clearError,
        ),
      ];
    }
    if (verify) {
      return [
        PaperField(
          email,
          '电子邮箱',
          step == _Step.register ? '输入电子邮箱' : '输入绑定的邮箱',
          type: TextInputType.emailAddress,
          nextFocus: codeFocus,
          enabled: enabled,
          onChanged: () => setState(() {
            error = null;
            code.clear();
            updateCooldown();
          }),
        ),
        gap(14),
        PaperField(
          code,
          '验证码',
          '6 位验证码',
          type: TextInputType.number,
          focus: codeFocus,
          enabled: enabled,
          onChanged: clearError,
          onSubmit: submit,
          send: SizedBox(
            width: 108,
            child: TextButton(
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
              onPressed: enabled && !sendingCode && !cooling ? () => submit(sendCode: true) : null,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  sendingCode
                      ? '发送中…'
                      : cooling
                      ? '$seconds 秒后重发'
                      : sameEmail
                      ? '重新获取'
                      : '获取验证码',
                  style: style(14, color: cooling ? c.muted : c.link),
                ),
              ),
            ),
          ),
        ),
      ];
    }
    if (login || setup) {
      return [
        if (step != _Step.reset) ...[
          PaperField(
            login ? account : newAccount,
            '林语号',
            login ? '输入林语号' : '以字母开头，4–20 位',
            icon: login ? 'auth-User' : null,
            focus: login ? accountFocus : null,
            showAccounts: login && recent.isNotEmpty && widget.onForget != null
                ? switchAccount
                : null,
            nextFocus: passwordFocus,
            enabled: enabled,
            onChanged: () {
              if (login && pwd.text.isNotEmpty) {
                pwd.clear();
                setState(() => passwordRevision++);
              }
              clearError();
            },
          ),
          gap(login ? 16 : 14),
        ],
        PaperField(
          pwd,
          login ? '密码' : '设置密码',
          login ? '输入密码' : '设置新密码',
          // Changing accounts must also reset the previous user's reveal toggle.
          key: ValueKey(passwordRevision),
          icon: login ? 'auth-LockSimple' : null,
          secret: true,
          enabled: enabled,
          focus: passwordFocus,
          nextFocus: login ? null : confirmFocus,
          onSubmit: login ? submit : null,
          onChanged: clearError,
        ),
        if (setup) ...[
          gap(14),
          PaperField(
            confirm,
            '确认密码',
            '再次输入密码',
            focus: confirmFocus,
            secret: true,
            enabled: enabled,
            onSubmit: submit,
            onChanged: clearError,
          ),
        ],
      ];
    }
    return [];
  }

  Widget heading() {
    final c = context.c;
    final subtitle = login && origin != defaultService
        ? Uri.tryParse(origin)?.authority ?? ''
        : step.subtitle;
    final small = MediaQuery.sizeOf(context).height < 740;
    Widget description(String value) => label(
      value,
      size: 14,
      height: 1.5,
      color: c.dark ? c.muted : const Color(0xff6e7e92),
      lines: login ? 1 : null,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            step.title,
            style: style(
              login ? 20 : 24,
              weight: login ? bold : FontWeight.w700,
              color: c.ink,
              height: login ? 31 / 20 : 1.4,
            ).copyWith(letterSpacing: login ? .5 : 0),
          ),
        ),
        gap(login ? (small ? 3 : 6) : 12),
        if (verify)
          // Keep the same line count even if the two descriptions wrap differently.
          Semantics(
            liveRegion: true,
            child: Stack(
              children: [
                Visibility(
                  visible: !cooling,
                  maintainState: true,
                  maintainAnimation: true,
                  maintainSize: true,
                  child: description(subtitle),
                ),
                Visibility(
                  visible: cooling,
                  maintainState: true,
                  maintainAnimation: true,
                  maintainSize: true,
                  child: description('验证码已发送，请查收'),
                ),
              ],
            ),
          )
        else
          description(subtitle),
        gap(
          login
              ? (small ? 13 : 21)
              : small
              ? 22
              : 32,
        ),
      ],
    );
  }

  Widget validation(double height) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: height),
    child: error == null
        ? null
        : Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Semantics(
                key: const ValueKey('auth-error'),
                liveRegion: true,
                child: label(
                  error!,
                  color: context.c.warningText,
                  size: 13,
                  lines: null,
                  align: TextAlign.center,
                ),
              ),
            ),
          ),
  );

  Widget consent() => PolicyConsent(
    agreed: agreed,
    toggle: busy
        ? null
        : () => setState(() {
            agreed = !agreed;
            error = null;
          }),
  );

  Widget loginPage() => LoginLayout(
    toolbar: header(),
    title: heading(),
    form: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...fields(),
        gap(MediaQuery.sizeOf(context).height < 740 ? 14 : 20),
        AuthSubmit(step.submit, onPressed: submit),
        validation(30),
      ],
    ),
    actions: AuthActions(recover: () => go(_Step.forgot), register: () => go(_Step.register)),
    consent: consent(),
  );

  Widget accountPage() {
    final small = MediaQuery.sizeOf(context).height < 740;
    return Scaffold(
      key: ValueKey(step),
      backgroundColor: context.c.bg,
      body: SafeArea(
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusScope.of(context).unfocus(),
          child: Column(
            children: [
              header(),
              Expanded(
                child: SingleChildScrollView(
                  primary: false,
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 540),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(28, small ? 22 : 41, 28, 30),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            heading(),
                            ...fields(),
                            if (terms) ...[gap(7), Center(child: consent())],
                            if (step != _Step.done) validation(terms ? 28 : 42),
                            FilledButton(
                              onPressed: busy || sendingCode ? null : submit,
                              style: FilledButton.styleFrom(
                                backgroundColor: context.c.primaryFill,
                                foregroundColor: Colors.white,
                                minimumSize: const Size(0, 50),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              child: label(busy ? '请稍候…' : step.submit, size: 16, weight: bold),
                            ),
                            if (step == _Step.server) ...[
                              gap(12),
                              Center(
                                child: link('恢复默认地址', () {
                                  address.text = defaultService;
                                  clearError();
                                }),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (busy && login) return const AccountProgress.signingIn();
    return PopScope(
      canPop: login && !busy,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !login) back();
      },
      child: login ? loginPage() : accountPage(),
    );
  }
}
