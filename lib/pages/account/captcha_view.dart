import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../api/core/api_client.dart';
import '../../api/core/api_exception.dart';
import '../../api/core/test_access.dart';
import '../../config/local.dart';
import '../../services/account/captcha.service.dart';

/// 阿里云验证码（一点即过/滑块/拼图）内嵌视图。
///
/// 通过人机验证后，由调用方创建手机号验证流程。
class CaptchaView extends StatefulWidget {
  /// 创建本次手机号验证流程。
  final Future<String?> Function(String captchaVerifyParam) verifyHandler;

  /// 校验通过回调，参数为服务端签发的 flow_id
  final ValueChanged<String> onVerified;

  const CaptchaView({
    super.key,
    required this.verifyHandler,
    required this.onVerified,
  });

  @override
  State<CaptchaView> createState() => _CaptchaViewState();
}

class _CaptchaViewState extends State<CaptchaView> {
  // Let the native slider receive the initial pointer and the entire drag
  // before the surrounding ListView can claim it as a scroll.
  static final _gestures = <Factory<OneSequenceGestureRecognizer>>{
    Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
  };

  WebViewController? _controller;
  double _height = 40;
  String? _error;
  bool _useHostedPage = true;
  bool _verifying = false;

  @override
  void initState() {
    super.initState();
    _loadPage();
  }

  /// （重）加载验证码页面。优先加载站点托管页（真实 origin/cookie 环境，
  /// 官方 App 接入文档做法）；托管页主框架加载失败时回退到内联 HTML
  /// （内容一致）。整页重载同时重置 SDK 初始化状态。
  void _loadPage() {
    _error = null;
    _height = 40;
    final controller = WebViewController();
    controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..enableZoom(false)
      ..setOverScrollMode(WebViewOverScrollMode.never)
      ..setVerticalScrollBarEnabled(false)
      ..setHorizontalScrollBarEnabled(false)
      ..setBackgroundColor(Colors.transparent)
      ..addJavaScriptChannel(
        'CaptchaLayout',
        onMessageReceived: (message) {
          if (!mounted || controller != _controller) return;
          final height = double.tryParse(message.message);
          if (height == null || !height.isFinite) return;
          final next = height.ceilToDouble().clamp(40.0, 600.0).toDouble();
          if (next != _height) setState(() => _height = next);
        },
      )
      ..addJavaScriptChannel('CaptchaChannel', onMessageReceived: _onMessage)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) async {
            // 校验页面脚本可用：托管页被 CSP 拦截时内联脚本不执行、也无资源
            // 错误事件，须主动探测。不可用则回退内联 HTML（loadHtmlString
            // 非 HTTP 响应、不受 CSP 限制，内容与托管页一致）
            var scriptOk = false;
            try {
              final result = await controller.runJavaScriptReturningResult(
                'typeof window.__renderCaptcha === "function"',
              );
              scriptOk = result.toString() == 'true';
            } catch (_) {}
            if (!scriptOk && _useHostedPage) {
              debugPrint('[CaptchaView] 托管页脚本不可用（CSP?），回退内联 HTML');
              if (!mounted) return;
              setState(() => _useHostedPage = false);
              _loadPage();
              return;
            }
            if (!mounted) return;
            try {
              await controller.runJavaScript(CaptchaPage.lockLayout);
              await controller.runJavaScript('window.__renderCaptcha()');
            } catch (e) {
              debugPrint('[CaptchaView] render call failed: $e');
            }
          },
          onWebResourceError: (err) {
            debugPrint(
              '[CaptchaView] Resource error: '
              '${err.errorType} — ${err.description}',
            );
            if (err.isForMainFrame == true && _useHostedPage && mounted) {
              setState(() => _useHostedPage = false);
              _loadPage();
            }
          },
        ),
      );
    if (_useHostedPage && TestAccess.enabled) {
      _loadTestPage(controller);
    } else if (_useHostedPage) {
      // 官方建议验证码页面禁用缓存，确保可及时获取最新验证码
      controller.loadRequest(
        CaptchaPage.pageUri,
        headers: const {'Cache-Control': 'no-cache'},
      );
    } else {
      controller.loadHtmlString(CaptchaPage.buildHtml(), baseUrl: kPowApiBase);
    }
    setState(() => _controller = controller);
  }

  // Keep credentials out of WebView navigation and third-party SDK requests.
  Future<void> _loadTestPage(WebViewController controller) async {
    try {
      final bytes = await ApiClient.bytes(CaptchaPage.pageUri.toString());
      if (!mounted || controller != _controller) return;
      await controller.loadHtmlString(utf8.decode(bytes), baseUrl: kPowApiBase);
    } catch (_) {
      if (!mounted || controller != _controller) return;
      _useHostedPage = false;
      _loadPage();
    }
  }

  Future<void> _onMessage(JavaScriptMessage msg) async {
    final parsed = CaptchaPage.parse(msg.message);
    if (!mounted) return;
    if (parsed.status == 'success' && parsed.token != null) {
      if (_verifying) return; // SDK 重复回调防护
      _verifying = true;
      debugPrint(
        '[CaptchaView] 验证通过，即时二次校验中 token len=${parsed.token!.length}',
      );
      String? flowId;
      try {
        flowId = await widget.verifyHandler(parsed.token!);
      } catch (e) {
        if (mounted) {
          setState(() => _error = e is ApiException ? e.message : '验证失败，请重试');
        }
        _verifying = false;
        return;
      }
      if (!mounted) return;
      _verifying = false;
      if (flowId != null) {
        widget.onVerified(flowId);
        return;
      }
      setState(() => _error = '验证失败，请重试');
      return;
    }
    if (parsed.message != null) {
      debugPrint('[CaptchaView] verify error: ${parsed.message}');
    }
    setState(() => _error = parsed.message ?? '验证失败，请重试');
  }

  @override
  Widget build(BuildContext context) {
    // 无加载指示：页面背景透明，SDK 渲染完成前自然为空白，
    // 避免加载图标在「通过一些测试」阶段闪现
    return SizedBox(
      height: _error == null ? _height : 80,
      width: double.infinity,
      child: _error != null
          ? _buildError(context)
          : _controller == null
          ? const SizedBox.shrink()
          : WebViewWidget(
              controller: _controller!,
              gestureRecognizers: _gestures,
            ),
    );
  }

  Widget _buildError(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              _error!,
              style: TextStyle(
                fontSize: 13,
                color: onSurface.withValues(alpha: 0.7),
              ),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: _loadPage,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Icon(
                Icons.refresh,
                size: 20,
                color: onSurface.withValues(alpha: 0.6),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
