// ignore_for_file: no_leading_underscores_for_local_identifiers

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:label_manager/widgets/snackbar.dart';
import 'package:label_manager/core/bootstrap.dart';

import 'package:label_manager/core/app.dart';
import 'package:label_manager/core/admin_connect_session.dart';
import 'package:label_manager/core/auto_login_guard.dart';
import 'package:label_manager/core/system_password.dart';
import 'package:label_manager/core/ui_scale.dart';
import 'package:label_manager/database/db_connection_status.dart';
import 'package:label_manager/database/db_result_utils.dart';
import 'package:label_manager/core/user.dart';
import 'package:label_manager/features/login/application/startup_login_service.dart';
import 'package:label_manager/features/login/application/user_access_service.dart';
import 'package:label_manager/features/login/presentation/user_access_serial_dialog.dart';
import 'package:label_manager/utils/log_context.dart';
import 'package:label_manager/utils/regression_debug_log.dart';
import 'package:label_manager/widgets/notice_display.dart';

const int startupNoticeContentFlex = 1;
const int startupNoticeAdFlex = 1;

@visibleForTesting
bool didNoticeUserChange(String? currentUserId, String? nextUserId) =>
  currentUserId != null &&
  nextUserId != null &&
  currentUserId.trim().toLowerCase() != nextUserId.trim().toLowerCase();

/// 독립적으로 호출 가능한 시작 다이얼로그
class StartupDialog extends StatefulWidget {
  final VoidCallback onLogin;
  final String? serverName;
  final bool forceNoticeClosed;
  final StartupLoginService? loginService;
  final UserAccessService? userAccessService;
  static Future<void>? _showFuture;
  static ModalRoute<void>? _showRoute;

  static bool get isCurrent => _showRoute?.isCurrent == true;

  static Future<void> show(
    BuildContext context, {
    required VoidCallback onLogin,
    String? serverName,
    bool forceNoticeClosed = false,
  }) async {
    final pending = _showFuture;
    if (pending != null) return pending;
    AutoLoginGuard.instance.configure(enabled: isAutoLogin);
    late final Future<void> future;
    future = showDialog<void>(
      context: context,
      barrierDismissible: false,
      traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
      builder: (dialogContext) {
        _showRoute = ModalRoute.of<void>(dialogContext);
        return StartupDialog(
          onLogin: onLogin,
          serverName: serverName,
          forceNoticeClosed: forceNoticeClosed,
        );
      },
    );
    _showFuture = future;
    try {
      await future;
    } finally {
      if (identical(_showFuture, future)) {
        _showFuture = null;
        _showRoute = null;
      }
    }
  }

  const StartupDialog({
    super.key,
    required this.onLogin,
    this.serverName,
    this.forceNoticeClosed = false,
    this.loginService,
    this.userAccessService,
  });

  @override
  State<StartupDialog> createState() => _StartupDialogState();
}

class _StartupDialogState extends State<StartupDialog> {
  final String _effectiveVersion = appVersion;
  String _effectiveContent = expandTabs('');
  bool _noticeClosed = false;
  bool _dontShowUntilNextUpdate = false;
  bool _noticeConfirmed = false;
  String? _noticeUserId;
  late final StartupLoginService _loginService;

  @override
  void initState() {
    super.initState();
    _loginService = widget.loginService ?? StartupLoginService();
    _noticeClosed = widget.forceNoticeClosed;
  }

  Future<void> _closeNotice() async {
    final userId = _noticeUserId;
    RegressionDebugLog.event(
      'updateNotice',
      'closeRequested',
      fields: {
        'userId': userId,
        'dontShowAgain': _dontShowUntilNextUpdate,
      },
    );
    if (userId != null) {
      await _loginService.updateNoticeState(
        userId: userId,
        dontShowAgain: _dontShowUntilNextUpdate,
      );
    }
    if (mounted) {
      setState(() {
        _noticeConfirmed = true;
        _noticeClosed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final fHeight = isDesktop ? 0.8 : 0.8;
    final dialogBody = _DialogBody(
      noticeClosed: _noticeClosed,
      onCloseNotice: _closeNotice,
      onLogin: widget.onLogin,
      dontShow: _dontShowUntilNextUpdate,
      onToggleDontShow: (v) => setState(() => _dontShowUntilNextUpdate = v),
      noticeVersion: _effectiveVersion,
      noticeContent: _effectiveContent,
      onNoticeUpdate: (result) {
        if (!mounted) return;
        final isSuppressed = result.notice.state == 1;
        final nextNoticeUserId = result.user?.userId;
        final userChanged = didNoticeUserChange(
          _noticeUserId,
          nextNoticeUserId,
        );
        setState(() {
          if (userChanged) _noticeConfirmed = false;
          _noticeUserId = nextNoticeUserId;
          _effectiveContent = expandTabs(result.notice.message);
          _dontShowUntilNextUpdate = isSuppressed;
          _noticeClosed =
              widget.forceNoticeClosed || _noticeConfirmed || isSuppressed;
        });
        RegressionDebugLog.event(
          'updateNotice',
          'noticeApplied',
          fields: {
            'userId': nextNoticeUserId,
            'messageLength': result.notice.message.length,
            'state': result.notice.state,
            'userChanged': userChanged,
            'forceClosed': widget.forceNoticeClosed,
            'confirmed': _noticeConfirmed,
            'closed': _noticeClosed,
          },
        );
      },
      serverName: widget.serverName,
      loginService: _loginService,
      userAccessService: widget.userAccessService,
    );

    return Dialog(
      insetPadding: lmInsetsAll(24),
      elevation: 8,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: Color(0x22000000)),
      ),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
        width: _noticeClosed ? lmSize(600) : MediaQuery.of(context).size.width * 0.8,
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * fHeight,
        ),
        child: Padding(
          padding: lmInsetsAll(12),
          child: dialogBody,
        ),
      ),
    );
  }
}

class _DialogBody extends StatefulWidget {
  final bool noticeClosed;
  final Future<void> Function() onCloseNotice;
  final VoidCallback onLogin;
  final bool dontShow;
  final ValueChanged<bool> onToggleDontShow;
  final String noticeVersion;
  final String noticeContent;
  final ValueChanged<StartupUserLookupResult> onNoticeUpdate;
  final String? serverName;
  final StartupLoginService? loginService;
  final UserAccessService? userAccessService;

  const _DialogBody({
    required this.noticeClosed,
    required this.onCloseNotice,
    required this.onLogin,
    required this.dontShow,
    required this.onToggleDontShow,
    required this.noticeVersion,
    required this.noticeContent,
    required this.onNoticeUpdate,
    this.serverName,
    this.loginService,
    this.userAccessService,
  });

  @override
  State<_DialogBody> createState() => _DialogBodyState();
}

class _DialogBodyState extends State<_DialogBody> {
  final _loginPanelKey = GlobalKey<_LoginPanelState>();
  late final TextEditingController userId;
  late final TextEditingController customerName;
  late final TextEditingController marketName;
  late final TextEditingController userName;
  late final TextEditingController password;

  @override
  void initState() {
    super.initState();
    userId = TextEditingController();
    customerName = TextEditingController();
    marketName = TextEditingController();
    userName = TextEditingController();
    password = TextEditingController();
    password.text = isAutoLogin || !isShowLogo ? '1234' : '';
  }

  @override
  void dispose() {
    userId.dispose();
    customerName.dispose();
    marketName.dispose();
    userName.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loginPanel = _LoginPanel(
      key: _loginPanelKey,
      userId: userId,
      customerName: customerName,
      marketName: marketName,
      userName: userName,
      password: password,
      dontShow: widget.dontShow,
      onToggleDontShow: widget.onToggleDontShow,
      onLogin: widget.onLogin,
      onUserIdCommit: widget.onNoticeUpdate,
      serverName: widget.serverName,
      loginService: widget.loginService,
      userAccessService: widget.userAccessService,
    );

    if (widget.noticeClosed) {
      return loginPanel;
    }

    return Builder(
      builder: (scaffoldContext) => Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 3, child: loginPanel),
          const SizedBox(width: 12),
          Expanded(
            flex: 7,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final keyboardOpen = MediaQuery.of(context).viewInsets.bottom > 0;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: NoticeDisplayPanel(
                        version: widget.noticeVersion,
                        content: widget.noticeContent,
                        contentFlex: startupNoticeContentFlex,
                        adFlex: startupNoticeAdFlex,
                      ),
                    ),
                    if (!keyboardOpen) ...[
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Checkbox(
                                key: const ValueKey(
                                  'startup-notice-suppress-checkbox',
                                ),
                                value: widget.dontShow,
                                onChanged: (v) => widget.onToggleDontShow(v ?? false),
                              ),
                              const Text('다음 업데이트까지 이 창 보지 않음'),
                              const Spacer(),
                              ElevatedButton(
                                onPressed: () async {
                                  showSnackBar(
                                    scaffoldContext,
                                    '공지사항 닫는 중...',
                                    type: SnackBarType.inProgress,
                                  );
                                  try {
                                    await widget.onCloseNotice();
                                  } catch (error, stackTrace) {
                                    debugLog(
                                      '공지 설정 저장 실패: $error\n$stackTrace',
                                    );
                                    if (scaffoldContext.mounted) {
                                      ScaffoldMessenger.of(
                                        scaffoldContext,
                                      ).hideCurrentSnackBar();
                                      showSnackBar(
                                        scaffoldContext,
                                        '공지 설정 저장에 실패했습니다.',
                                        type: SnackBarType.error,
                                      );
                                    }
                                    return;
                                  }
                                  if (scaffoldContext.mounted) {
                                    ScaffoldMessenger.of(
                                      scaffoldContext,
                                    ).hideCurrentSnackBar();
                                  }
                                },
                                child: const Text('확인'),
                              ),
                            ],
                          ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _LoginPanel extends StatefulWidget {
  final TextEditingController userId, customerName, marketName, userName, password;
  final bool dontShow;
  final ValueChanged<bool> onToggleDontShow;
  final VoidCallback onLogin;
  final ValueChanged<StartupUserLookupResult>? onUserIdCommit;
  final String? serverName;
  final StartupLoginService? loginService;
  final UserAccessService? userAccessService;

  const _LoginPanel({
    super.key,
    required this.userId,
    required this.customerName,
    required this.marketName,
    required this.userName,
    required this.password,
    required this.dontShow,
    required this.onToggleDontShow,
    required this.onLogin,
    this.onUserIdCommit,
    this.serverName,
    this.loginService,
    this.userAccessService,
  });

  @override
  State<_LoginPanel> createState() => _LoginPanelState();
}

class _LoginPanelState extends State<_LoginPanel> {
  late final StartupLoginService _loginService;
  late final UserAccessService _userAccessService;
  String _infoText = '';
  final FocusNode _userIdFocus = FocusNode();
  final FocusNode _passwordFocus = FocusNode();
  final FocusNode _loginButtonFocus = FocusNode();
  bool _saveId = false;
  User? _userInfo;
  bool _dialogClosed = false;
  bool _autoLoginTriggered = false;
  bool _userIdEdited = false;
  int _userLookupGeneration = 0;

  Future<void> _closeDialog() async {
    if (_dialogClosed) return;
    _dialogClosed = true;
    try {
      final navigator = Navigator.of(context, rootNavigator: true);
      if (navigator.canPop()) {
        await navigator.maybePop();
      }
    } catch (_) {
      // 무시
    }
  }

  @override
  void initState() {
    super.initState();
    _loginService = widget.loginService ?? StartupLoginService();
    _userAccessService = widget.userAccessService ?? UserAccessService();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getString('user_id') ?? '';
    final saveId = prefs.getBool('save_id') ?? false;

    if (mounted) {
      final restoreUserId =
          !_userIdEdited && widget.userId.text.trim().isEmpty;
      RegressionDebugLog.event(
        'savedUserId',
        'preferencesResolved',
        fields: {
          'savedUserId': userId,
          'saveId': saveId,
          'restore': restoreUserId,
          'edited': _userIdEdited,
          'currentInput': widget.userId.text.trim(),
        },
      );
      setState(() {
        if (restoreUserId) widget.userId.text = userId;
        _saveId = saveId;
      });
      // 저장된 ID가 있으면 바로 공지사항을 가져옵니다.
      if (restoreUserId && userId.isNotEmpty) {
        _onUserIdFieldCommit(userId);
      }
    }
  }

  Future<void> _onUserIdFieldCommit(String userIdText) async {
    const notFoundId = '잘못된 ID입니다!';
    final inputId = userIdText.trim();

    if (inputId.isEmpty) {
      if (mounted) FocusScope.of(context).requestFocus(_userIdFocus);
      return;
    }

    final requestGeneration = ++_userLookupGeneration;
    RegressionDebugLog.event(
      'savedUserId',
      'lookupStarted',
      fields: {'generation': requestGeneration, 'userId': inputId},
    );

    try {
      final result = await _loginService.lookupUser(inputId);
      if (!mounted ||
          requestGeneration != _userLookupGeneration ||
          widget.userId.text.trim().toLowerCase() != inputId.toLowerCase()) {
        RegressionDebugLog.event(
          'savedUserId',
          'lookupDiscarded',
          fields: {
            'generation': requestGeneration,
            'latestGeneration': _userLookupGeneration,
            'mounted': mounted,
            'currentInput': widget.userId.text.trim(),
            'requestedUserId': inputId,
          },
        );
        return;
      }
      widget.onUserIdCommit?.call(result);

      _userInfo = result.user;
      RegressionDebugLog.event(
        'savedUserId',
        'lookupApplied',
        fields: {
          'generation': requestGeneration,
          'userId': inputId,
          'found': _userInfo != null,
        },
      );

      if (_userInfo != null) {
        widget.customerName.text = _userInfo!.customerName;
        widget.marketName.text = _userInfo!.marketName;
        widget.userName.text = _userInfo!.name;

        if (mounted) {
          setState(() => _infoText = '');
          FocusScope.of(context).requestFocus(_passwordFocus);
        }
        _maybeAutoLogin();
      } else {
        widget.customerName.text = '';
        widget.marketName.text = '';
        widget.userName.text = '';

        if (mounted) {
          setState(() => _infoText = notFoundId);
          FocusScope.of(context).requestFocus(_userIdFocus);
        }
      }
    } catch (e) {
      if (!mounted || requestGeneration != _userLookupGeneration) {
        RegressionDebugLog.event(
          'savedUserId',
          'lookupErrorDiscarded',
          fields: {
            'generation': requestGeneration,
            'latestGeneration': _userLookupGeneration,
            'mounted': mounted,
            'error': e,
          },
        );
        return;
      }
      var errmsg = e.toString();
      errmsg = stripLeadingBracketTags(errmsg);
      debugLog('Exception: $errmsg');

      if (mounted) {
        if (errmsg.contains('No rows in result')) {
          errmsg = notFoundId;
        }
        setState(() => _infoText = errmsg);
        FocusScope.of(context).requestFocus(_userIdFocus);
      }
    }
  }

  void _onUserIdChanged(String value) {
    _userIdEdited = true;
    _userLookupGeneration += 1;
    RegressionDebugLog.event(
      'savedUserId',
      'inputChanged',
      fields: {'generation': _userLookupGeneration, 'input': value.trim()},
    );
    _userInfo = null;
    widget.customerName.clear();
    widget.marketName.clear();
    widget.userName.clear();
    setState(() => _infoText = '');
  }

  Future<void> _onPasswordFieldCommit(String passwordText) async {
    if (passwordText.isNotEmpty) {
      if (mounted) FocusScope.of(context).requestFocus(_loginButtonFocus);
    } else {
      if (mounted) FocusScope.of(context).requestFocus(_passwordFocus);
    }
  }

  void _startLogin() {
    showSnackBar(
      context,
      '로그인(Login) 처리 중 입니다...',
      type: SnackBarType.inProgress,
    );
    unawaited(_onLoginButtonPressed(widget.password.text));
  }

  void _maybeAutoLogin() {
    if (!isAutoLogin || _autoLoginTriggered) return;
    final canLogin = widget.userId.text.trim().isNotEmpty &&
        _userInfo != null &&
        widget.password.text.isNotEmpty;
    if (!canLogin) return;
    _autoLoginTriggered = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _startLogin();
    });
  }

  Future<void> _onLoginButtonPressed(String inputPwd) async {
    debugLog(START);

    if (_userInfo == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        setState(() => _infoText = '아이디를 먼저 조회해주세요.');
        FocusScope.of(context).requestFocus(_userIdFocus);
      }
      debugLog(END);
      return;
    }
    final authenticationMode = loginAuthenticationModeFor(
      user: _userInfo!,
      inputPassword: inputPwd,
      directPassword: directPasswordForDate(),
      systemPassword: systemPasswordForDate(),
    );
    if (authenticationMode == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        setState(() => _infoText = equalsIgnoreCase(_userInfo!.userId, User.SYSTEM)
            ? '시스템 계정 패스워드가 올바르지 않습니다!'
            : '패스워드가 올바르지 않습니다!');
        FocusScope.of(context).requestFocus(_passwordFocus);
      }
      debugLog(END);
      return;
    }

    try {
      if (userAccessAuthorizationRequired(authenticationMode)) {
        final authorized = await _userAccessService.authorize(
          user: _userInfo!,
          promptSerial: (temporaryNumber) => showUserAccessSerialDialog(
            context,
            temporaryNumber,
          ),
        );
        if (!authorized) {
          debugLog(END);
          return;
        }
      }

      await _loginService.login(
        user: _userInfo!,
        authenticationMode: authenticationMode,
      );

      if (!mounted) return;

      setWindowTitle('$WINDOW_TITLE_PREFIX - ${widget.serverName}');
      await _closeDialog();

      // 다이얼로그가 완전히 닫힌 후 onLogin 콜백을 실행합니다.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        widget.onLogin();
      });
    }
    catch (e) {
      _loginService.clearSession();
      final errmsg = e.toString();
      _infoText = stripLeadingBracketTags(errmsg);
      debugLog('Exception: $errmsg');
      if (mounted) { setState(() => _infoText = stripLeadingBracketTags(errmsg)); }
    }
    finally {
      if (mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
      }
      debugLog(END);
    }
  }

  Future<void> _onCancelButtonPressed() async {
    _loginService.clearSession();
    widget.customerName.clear();
    widget.marketName.clear();
    widget.userName.clear();
    widget.password.clear();
    _infoText = '';
    
    if (!_saveId) {
       widget.userId.clear();
       _userIdFocus.requestFocus();
    }

    if (mounted) {
      await _closeDialog();
    }
  }

  @override
  Widget build(BuildContext context) {
    // 로그인 버튼 활성화 조건
    final bool canLogin =
			widget.userId.text.trim().isNotEmpty && _userInfo != null && widget.password.text.isNotEmpty;

    InputDecoration _dec(String hint) => InputDecoration(
				isDense: true,
				hintText: hint,
				border: const OutlineInputBorder(),
        contentPadding: lmInsetsSymmetric(horizontal: 10, vertical: 10),
			);

    double _measureCharWidth(TextStyle style, {String sample = '가'}) {
      final painter = TextPainter(
        text: TextSpan(text: sample, style: style),
        maxLines: 1,
        textDirection: TextDirection.ltr,
      )..layout();
      return painter.size.width;
    }

    final TextStyle _inlineLabelStyle = const TextStyle(color: Color(0xFF333333));
    final double _oneChar = _measureCharWidth(_inlineLabelStyle);
    final double _inlineLabelWidth = lmSize((90.0 - _oneChar).clamp(50.0, 90.0));
    final double _fieldLabelWidth = lmSize((90.0 - _oneChar).clamp(50.0, 90.0));

    Widget _kLabel(String text) => SizedBox(
      width: _inlineLabelWidth,
      child: Text(text, textAlign: TextAlign.right, style: _inlineLabelStyle),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        return _InlayPanel(
          margin: lmInsetsOnly(top: 2),
          child: SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '사용자 인증',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF202020),
                        ) ??
                        const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                  SizedBox(height: lmSize(isDesktop ? 16 : 6)),
                  _LabeledField(
                    label: '접속 서버',
                    labelWidth: _fieldLabelWidth,
                    child: Text(
                      (widget.serverName == null || widget.serverName!.isEmpty) ? '라벨매니저' : widget.serverName!,
                      style: const TextStyle(fontWeight: FontWeight.w600, color: Color(0xFF1A1A1A)),
                    ),
                  ),
                  SizedBox(height: lmSize(6)),
                  _LabeledField(
                    label: '접속 상태',
                    labelWidth: _fieldLabelWidth,
                    child: ValueListenableBuilder<bool?>(
                      valueListenable: DbConnectionStatus.instance.up,
                      builder: (context, up, _) {
                        return ValueListenableBuilder<bool>(
                          valueListenable: DbConnectionStatus.instance.reconnecting,
                          builder: (context, reconnecting, _) {
                            final String statusText = up == null
                                ? '확인 중'
                                : (up ? '연결 양호' : (reconnecting ? '끊김 - 재연결 중' : '끊김'));
                            return Text(
                              statusText,
                              style: const TextStyle(fontWeight: FontWeight.w600, color: Color(0xFF1A1A1A)),
                            );
                          },
                        );
                      },
                    ),
                  ),
                  SizedBox(height: lmSize(8)),
                  Row(
                    children: [
                      _kLabel('아이디'),
                      SizedBox(width: lmSize(8)),
                      Expanded(
                        child: Focus(
                          onFocusChange: (hasFocus) {
                            if (!hasFocus) _onUserIdFieldCommit(widget.userId.text);
                          },
                          child: TextField(
                            key: const ValueKey('startup-login-user-id'),
                            controller: widget.userId,
                            focusNode: _userIdFocus,
                            autofocus: true,
                            decoration: _dec('아이디'),
                            textInputAction: TextInputAction.done,
                            onChanged: _onUserIdChanged,
                            onSubmitted: (value) => _onUserIdFieldCommit(value),
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: lmSize(8)),
                  Row(
                    children: [
                      _kLabel('업체명'),
                      SizedBox(width: lmSize(8)),
                      Expanded(
                        child: ExcludeFocus(
                          excluding: true,
                          child: TextField(
                            controller: widget.customerName,
                            readOnly: true,
                            decoration: _dec('업체명'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: lmSize(8)),
                  Row(
                    children: [
                      _kLabel('지점명'),
                      SizedBox(width: lmSize(8)),
                      Expanded(
                        child: ExcludeFocus(
                          excluding: true,
                          child: TextField(
                            controller: widget.marketName,
                            readOnly: true,
                            decoration: _dec('지점명'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: lmSize(8)),
                  Row(
                    children: [
                      _kLabel('사용자 이름'),
                      SizedBox(width: lmSize(8)),
                      Expanded(
                        child: ExcludeFocus(
                          excluding: true,
                          child: TextField(
                            key: const ValueKey('startup-login-user-name'),
                            controller: widget.userName,
                            readOnly: true,
                            decoration: _dec('사용자 이름'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: lmSize(8)),
                  Row(
                    children: [
                      _kLabel('비밀번호'),
                      SizedBox(width: lmSize(8)),
                      Expanded(
                        child: TextField(
                          key: const ValueKey('startup-login-password'),
                          controller: widget.password,
                          focusNode: _passwordFocus,
                          obscureText: true,
                          decoration: _dec('비밀번호'),
                          onChanged: (value) => setState(() => _infoText = ''),
                          onSubmitted: (value) => _onPasswordFieldCommit(value),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: lmSize(8)),
                  _LabeledField(
                    height: lmSize(isDesktop ? 160 : 76),
                    child: Text(
                      _infoText,
                      key: const ValueKey('startup-login-info-text'),
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                  const SizedBox(height: 0),
                  Row(
                    children: [
                      Checkbox(
                        value: _saveId,
                        onChanged: (v) => setState(() => _saveId = v ?? false),
                      ),
                      const Text('아이디 저장'),
                      const Spacer(),
                    ],
                  ),
                  const SizedBox(height: 0),
                  Row(
                    children: [
                      const Spacer(),
                      Builder(
                        builder: (scaffoldContext) => OutlinedButton(
                          onPressed: () {
                            showSnackBar(
                              scaffoldContext,
                              '취소 처리 중...',
                              type: SnackBarType.inProgress,
                              onVisible: () {
                                ScaffoldMessenger.of(scaffoldContext).hideCurrentSnackBar();
                                _onCancelButtonPressed();
                              },
                            );
                          },
                          child: const Text('취소'),
                        ),
                      ),
                      SizedBox(width: lmSize(8)),
                      Builder(
                        builder: (scaffoldContext) => ElevatedButton(
                          onPressed: canLogin
                              ? _startLogin
                              : null,
                          focusNode: _loginButtonFocus,
                          child: const Text('로그인'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _userIdFocus.dispose();
    _passwordFocus.dispose();
    _loginButtonFocus.dispose();
    _savePreferences();
    super.dispose();
  }

  Future<void> _savePreferences() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('save_id', _saveId);
    await prefs.setString('user_id', _saveId ? widget.userId.text : '');
  }
}

class _LabeledField extends StatelessWidget {
  final String? label;
  final Widget child;
  final double? height;
  final double? labelWidth;
  const _LabeledField({this.label, required this.child, this.height, this.labelWidth});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (label != null) ...[
          SizedBox(
            width: labelWidth ?? lmSize(90),
            child: Text(
              label!,
              textAlign: TextAlign.right,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: const Color(0xFF2A2A2A),
                        fontWeight: FontWeight.w600,
                      ),
            ),
          ),
          SizedBox(width: lmSize(8)),
        ],
        Expanded(
          child: Container(
            height: height,
            padding: lmInsetsSymmetric(horizontal: 10, vertical: 10),
            decoration: () {
              final isAndroid = Theme.of(context).platform == TargetPlatform.android;
              return isAndroid
                ? BoxDecoration(
                    color: const Color(0xFFFDFDFD),
                    border: Border.all(color: const Color(0x11000000)),
                    borderRadius: BorderRadius.circular(4),
                  )
                : BoxDecoration(
                    color: const Color(0xFFFFFFFF),
                    border: Border.all(color: const Color(0x22000000)),
                    borderRadius: BorderRadius.circular(6),
                    boxShadow: const [
                      BoxShadow(color: Color(0x08000000), blurRadius: 4, offset: Offset(0, 1)),
                    ],
                  );
            }(),
            child: DefaultTextStyle.merge(
              style: const TextStyle(color: Color(0xFF1F1F1F)),
              child: child,
            ),
          ),
        ),
      ],
    );
  }
}

class _InlayPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry margin;
  const _InlayPanel({required this.child, this.margin = EdgeInsets.zero});

  @override
  Widget build(BuildContext context) {
    final isAndroid = Theme.of(context).platform == TargetPlatform.android;
    final BoxDecoration deco = isAndroid
        ? BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0x11000000)),
          )
        : BoxDecoration(
            color: const Color(0xFFFAFAFC),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0x22000000)),
            boxShadow: const [
              BoxShadow(color: Color(0x14000000), blurRadius: 10, offset: Offset(0, 3)),
              BoxShadow(color: Color(0x08000000), blurRadius: 3, offset: Offset(0, 0)),
            ],
          );
    return Container(
      margin: margin,
      decoration: deco,
      padding: lmInsetsAll(isAndroid ? 12 : 14),
      child: child,
    );
  }
}
