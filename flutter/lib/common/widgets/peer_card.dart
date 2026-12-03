import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common/widgets/dialog.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/peer_tab_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

import '../../common.dart';
import '../../common/formatter/id_formatter.dart';
import '../../models/peer_model.dart';
import '../../models/platform_model.dart';
import '../../desktop/widgets/material_mod_popup_menu.dart' as mod_menu;
import '../../desktop/widgets/popup_menu.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;

typedef PopupMenuEntryBuilder = Future<List<mod_menu.PopupMenuEntry<String>>>
    Function(BuildContext);

enum PeerUiType { grid, tile, list }

final peerCardUiType = PeerUiType.grid.obs;

bool? hideUsernameOnCard;

Color getPlatformColor(String platform, bool isDark) {
  final p = platform.toLowerCase();
  if (p.contains('android')) {
    return isDark ? const Color(0xFF34D399) : const Color(0xFF059669);
  } else if (p.contains('mac') || p.contains('ios')) {
    return isDark ? Colors.white : const Color(0xFF334155);
  } else if (p.contains('linux')) {
    return isDark ? const Color(0xFFFB923C) : const Color(0xFFEA580C);
  } else {
    return isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
  }
}

class _PeerCard extends StatefulWidget {
  final Peer peer;
  final PeerTabIndex tab;
  final Function(BuildContext, String) connect;
  final PopupMenuEntryBuilder popupMenuEntryBuilder;

  const _PeerCard(
      {required this.peer,
      required this.tab,
      required this.connect,
      required this.popupMenuEntryBuilder,
      Key? key})
      : super(key: key);

  @override
  _PeerCardState createState() => _PeerCardState();
}

/// State for the connection page.
class _PeerCardState extends State<_PeerCard>
    with AutomaticKeepAliveClientMixin {
  var _menuPos = RelativeRect.fill;
  List<mod_menu.PopupMenuEntry<String>>? _preloadedItems;
  final double _cardRadius = 16;
  final double _tileRadius = 5;
  final double _borderWidth = 2;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _preloadMenu();
    });
  }

  @override
  void didUpdateWidget(_PeerCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.peer.id != widget.peer.id) {
      _preloadMenu();
    }
  }

  void _preloadMenu() {
    super.widget.popupMenuEntryBuilder(context).then((items) {
      if (mounted) {
        _preloadedItems = items;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Obx(() =>
        stateGlobal.isPortrait.isTrue ? _buildPortrait() : _buildLandscape());
  }

  Widget gestureDetector({required Widget child}) {
    final PeerTabModel peerTabModel = Provider.of(context);
    final peer = super.widget.peer;
    return GestureDetector(
        // Web card actions have their own semantics; preserve pointer double-clicks.
        excludeFromSemantics: isWebDesktop,
        onDoubleTap: peerTabModel.multiSelectionMode
            ? null
            : () => widget.connect(context, peer.id),
        onTap: () {
          if (peerTabModel.multiSelectionMode) {
            peerTabModel.select(peer);
          } else {
            if (isMobile) {
              widget.connect(context, peer.id);
            } else {
              peerTabModel.select(peer);
            }
          }
        },
        onLongPress: () => peerTabModel.select(peer),
        child: child);
  }

  Widget _buildPortrait() {
    final peer = super.widget.peer;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF171B24) : Colors.white;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 3.5),
      decoration: BoxDecoration(
        gradient: isDark
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF1C212E), Color(0xFF141822)],
              )
            : null,
        color: isDark ? null : cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: peer.online
              ? (isDark
                  ? const Color(0xFF10B981).withValues(alpha: 0.35)
                  : const Color(0xFF10B981).withValues(alpha: 0.45))
              : (isDark ? const Color(0x22FFFFFF) : const Color(0xFFE2E8F0)),
          width: 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.05),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: gestureDetector(
          child: _buildPeerTile(context, peer, null),
        ),
      ),
    );
  }

  Widget _buildLandscape() {
    final peer = super.widget.peer;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final RxBool isHovered = false.obs;

    return MouseRegion(
      onEnter: (_) => isHovered.value = true,
      onExit: (_) => isHovered.value = false,
      child: gestureDetector(
        child: Obx(() {
          final hovered = isHovered.value;
          final isGrid = peerCardUiType.value == PeerUiType.grid;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF161922) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: hovered
                    ? MyTheme.accent
                    : (isDark ? const Color(0xFF2E3648) : const Color(0xFFCBD5E1)),
                width: hovered ? 1.4 : 1.1,
              ),
              boxShadow: [
                BoxShadow(
                  color: hovered
                      ? MyTheme.accent.withValues(alpha: 0.18)
                      : Colors.black.withValues(alpha: isDark ? 0.25 : 0.04),
                  blurRadius: hovered ? 10 : 5,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: isGrid
                ? _buildPeerCard(context, peer, null)
                : _buildPeerTile(context, peer, null),
          );
        }),
      ),
    );
  }

  bool _showNote(Peer peer) {
    return peerTabShowNote(widget.tab) && peer.note.isNotEmpty;
  }

  Widget _buildPortraitChild(Peer peer) {
    final name = hideUsernameOnCard == true
        ? peer.hostname
        : '${peer.username}${peer.username.isNotEmpty && peer.hostname.isNotEmpty ? '@' : ''}${peer.hostname}';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = Theme.of(context).textTheme.titleLarge?.color;
    final subColor = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final showNote = _showNote(peer);
    final platformColor = getPlatformColor(peer.platform, isDark);
    final badgeRingColor = isDark ? const Color(0xFF181C27) : Colors.white;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 40,
            height: 40,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: platformColor.withValues(alpha: isDark ? 0.18 : 0.12),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: platformColor.withValues(alpha: isDark ? 0.35 : 0.28),
                      width: 1.0,
                    ),
                  ),
                  child: Center(
                    child: getPlatformImage(
                      peer.platform,
                      size: 21,
                      color: platformColor,
                    ),
                  ),
                ),
                if (_shouldBuildPasswordIcon(peer))
                  Positioned(
                    top: -2,
                    left: -2,
                    child: Container(
                      padding: const EdgeInsets.all(2.5),
                      decoration: BoxDecoration(
                        color: MyTheme.accent,
                        shape: BoxShape.circle,
                        border: Border.all(color: badgeRingColor, width: 1.2),
                      ),
                      child: const Icon(Icons.key, size: 7, color: Colors.white),
                    ),
                  ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: peer.online
                          ? const Color(0xFF10B981)
                          : (isDark ? const Color(0xFF475569) : const Color(0xFF94A3B8)),
                      border: Border.all(color: badgeRingColor, width: 1.8),
                      boxShadow: peer.online
                          ? [
                              BoxShadow(
                                color: const Color(0xFF10B981).withValues(alpha: 0.6),
                                blurRadius: 5,
                                spreadRadius: 0.5,
                              ),
                            ]
                          : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        peer.alias.isEmpty ? formatID(peer.id) : peer.alias,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'WorkSans',
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.35,
                          color: textColor,
                        ),
                      ),
                    ),
                    if (peer.alias.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(left: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0x16FFFFFF) : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          formatID(peer.id),
                          style: TextStyle(
                            fontFamily: 'WorkSans',
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: subColor,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Icon(
                      Icons.devices_rounded,
                      size: 12,
                      color: subColor.withValues(alpha: 0.8),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        name.isEmpty ? peer.platform : name,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.1,
                          color: subColor,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (showNote)
                      Container(
                        margin: const EdgeInsets.only(left: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: MyTheme.accent.withValues(alpha: isDark ? 0.16 : 0.12),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          peer.note,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                            color: MyTheme.accent,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          checkBoxOrActionMorePortrait(peer),
        ],
      ),
    );
  }

  makeChild(bool isPortrait, Peer peer) {
    if (isPortrait) {
      return _buildPortraitChild(peer);
    }
    final name = hideUsernameOnCard == true
        ? peer.hostname
        : '${peer.username}${peer.username.isNotEmpty && peer.hostname.isNotEmpty ? '@' : ''}${peer.hostname}';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = Theme.of(context).textTheme.titleLarge?.color;
    final greyStyle = TextStyle(
        fontSize: isPortrait ? 11.5 : 11,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.1,
        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B));
    final showNote = _showNote(peer);
    final platformColor = getPlatformColor(peer.platform, isDark);

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: isPortrait ? 10 : 8,
        vertical: isPortrait ? 6 : 0,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            decoration: BoxDecoration(
              color: platformColor.withValues(alpha: isDark ? 0.2 : 0.12),
              borderRadius: BorderRadius.circular(isPortrait ? 9 : 8),
              border: Border.all(
                color: platformColor.withValues(alpha: isDark ? 0.35 : 0.25),
                width: 1.0,
              ),
            ),
            alignment: Alignment.center,
            width: isPortrait ? 36 : 34,
            height: isPortrait ? 36 : 34,
            child: Stack(
              children: [
                Center(
                  child: getPlatformImage(
                    peer.platform,
                    size: isPortrait ? 22 : 19,
                    color: platformColor,
                  ),
                ),
                if (_shouldBuildPasswordIcon(peer))
                  Positioned(
                    top: 2,
                    left: 2,
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: MyTheme.accent,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.key, size: 7, color: Colors.white),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Container(
                      width: 6.5,
                      height: 6.5,
                      margin: const EdgeInsets.only(right: 6),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: peer.online
                            ? const Color(0xFF10B981)
                            : (isDark ? const Color(0xFF4B5563) : const Color(0xFF9CA3AF)),
                        boxShadow: peer.online
                            ? [
                                BoxShadow(
                                  color: const Color(0xFF10B981).withValues(alpha: 0.6),
                                  blurRadius: 4,
                                  spreadRadius: 1,
                                ),
                              ]
                            : null,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        peer.alias.isEmpty ? formatID(peer.id) : peer.alias,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'WorkSans',
                          fontSize: isPortrait ? 14.5 : 13.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.3,
                          color: textColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Flexible(
                      child: Tooltip(
                        message: name,
                        waitDuration: const Duration(seconds: 1),
                        child: Text(
                          name,
                          style: greyStyle,
                          textAlign: TextAlign.start,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    if (showNote)
                      Expanded(
                        child: Tooltip(
                          message: peer.note,
                          waitDuration: const Duration(seconds: 1),
                          child: Text(
                            peer.note,
                            style: greyStyle,
                            textAlign: TextAlign.start,
                            overflow: TextOverflow.ellipsis,
                          ).marginOnly(left: 8),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          isPortrait
              ? checkBoxOrActionMorePortrait(peer)
              : checkBoxOrActionMoreLandscape(peer, isTile: true),
        ],
      ),
    );
  }

  Widget _buildPeerTile(
      BuildContext context, Peer peer, Rx<BoxDecoration?>? deco) {
    hideUsernameOnCard ??=
        bind.mainGetBuildinOption(key: kHideUsernameOnCard) == 'Y';
    final colors = _frontN(peer.tags, 25)
        .map((e) => gFFI.abModel.getCurrentAbTagColor(e))
        .toList();
    return Tooltip(
      message: !(isDesktop || isWebDesktop)
          ? ''
          : peer.tags.isNotEmpty
              ? '${translate('Tags')}: ${peer.tags.join(', ')}'
              : '',
      child: Stack(
        alignment: Alignment.center,
        children: [
          makeChild(stateGlobal.isPortrait.isTrue, peer),
          if (colors.isNotEmpty)
            Positioned(
              top: 4,
              right: stateGlobal.isPortrait.isTrue ? 20 : 12,
              child: CustomPaint(
                painter: TagPainter(radius: 3, colors: colors),
              ),
            )
        ],
      ),
    );
  }

  Widget _buildPeerCard(
      BuildContext context, Peer peer, Rx<BoxDecoration?>? deco) {
    hideUsernameOnCard ??=
        bind.mainGetBuildinOption(key: kHideUsernameOnCard) == 'Y';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = Theme.of(context).textTheme.titleLarge?.color;
    final name = hideUsernameOnCard == true
        ? peer.hostname
        : '${peer.username}${peer.username.isNotEmpty && peer.hostname.isNotEmpty ? '@' : ''}${peer.hostname}';
    final platformColor = getPlatformColor(peer.platform, isDark);

    final child = Padding(
      padding: const EdgeInsets.all(12.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: peer.online
                      ? const Color(0xFF10B981)
                      : (isDark ? const Color(0xFF4B5563) : const Color(0xFF9CA3AF)),
                  boxShadow: peer.online
                      ? [
                          BoxShadow(
                            color: const Color(0xFF10B981).withValues(alpha: 0.6),
                            blurRadius: 5,
                            spreadRadius: 1,
                          ),
                        ]
                      : null,
                ),
              ),
              checkBoxOrActionMoreLandscape(peer, isTile: false),
            ],
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: platformColor.withValues(alpha: isDark ? 0.2 : 0.12),
              shape: BoxShape.circle,
              border: Border.all(
                color: platformColor.withValues(alpha: isDark ? 0.35 : 0.25),
                width: 1.0,
              ),
            ),
            child: getPlatformImage(
              peer.platform,
              size: 36,
              color: platformColor,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            peer.alias.isEmpty ? formatID(peer.id) : peer.alias,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'WorkSans',
              fontSize: 14,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
              color: textColor,
            ),
          ),
          const SizedBox(height: 2),
          Tooltip(
            message: name,
            waitDuration: const Duration(seconds: 1),
            child: Text(
              name,
              style: TextStyle(
                fontSize: 11,
                color: textColor?.withValues(alpha: 0.55),
              ),
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (_showNote(peer))
            Tooltip(
              message: peer.note,
              waitDuration: const Duration(seconds: 1),
              child: Text(
                peer.note,
                style: TextStyle(
                  fontSize: 10,
                  color: textColor?.withValues(alpha: 0.45),
                ),
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
    );

    final colors = _frontN(peer.tags, 25)
        .map((e) => gFFI.abModel.getCurrentAbTagColor(e))
        .toList();
    return Tooltip(
      message: peer.tags.isNotEmpty
          ? '${translate('Tags')}: ${peer.tags.join(', ')}'
          : '',
      child: Stack(children: [
        child,
        if (_shouldBuildPasswordIcon(peer))
          Positioned(
            top: 6,
            left: 20,
            child: Icon(Icons.key, size: 10, color: MyTheme.accent),
          ),
        if (colors.isNotEmpty)
          Positioned(
            top: 6,
            right: 28,
            child: CustomPaint(
              painter: TagPainter(radius: 3, colors: colors),
            ),
          )
      ]),
    );
  }

  List _frontN<T>(List list, int n) {
    if (list.length <= n) {
      return list;
    } else {
      return list.sublist(0, n);
    }
  }

  Widget checkBoxOrActionMorePortrait(Peer peer) {
    final PeerTabModel peerTabModel = Provider.of(context);
    final selected = peerTabModel.isPeerSelected(peer.id);
    if (peerTabModel.multiSelectionMode) {
      final checkbox = Padding(
        padding: const EdgeInsets.all(12),
        child: selected
            ? Icon(
                Icons.check_box,
                color: MyTheme.accent,
              )
            : Icon(Icons.check_box_outline_blank),
      );
      return isWebDesktop
          ? Semantics(
              container: true,
              label: formatID(peer.id),
              checked: selected,
              onTap: () => peerTabModel.select(peer),
              child: checkbox)
          : checkbox;
    } else {
      if (isWebDesktop) return _actionMoreWeb(peer);
      final isDark = Theme.of(context).brightness == Brightness.dark;
      return Builder(
        builder: (btnContext) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            final cardBox = context.findRenderObject() as RenderBox?;
            final box = btnContext.findRenderObject() as RenderBox?;
            if (cardBox != null && cardBox.hasSize) {
              final cardRect = cardBox.localToGlobal(Offset.zero) & cardBox.size;
              final buttonRect = (box != null && box.hasSize)
                  ? (box.localToGlobal(Offset.zero) & box.size)
                  : cardRect;
              final x = buttonRect.right;
              final y = cardRect.bottom + 5.0;
              _menuPos = RelativeRect.fromLTRB(x, y, x, y);
            } else if (box != null && box.hasSize) {
              final buttonRect = box.localToGlobal(Offset.zero) & box.size;
              final x = buttonRect.right;
              final y = buttonRect.bottom + 8.0;
              _menuPos = RelativeRect.fromLTRB(x, y, x, y);
            }
            _showPeerMenu(peer.id);
          },
          child: Container(
            width: 32,
            height: 32,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              color: isDark ? const Color(0x14FFFFFF) : const Color(0x0A000000),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isDark ? const Color(0x18FFFFFF) : const Color(0x0E000000),
                width: 1.0,
              ),
            ),
            child: Center(
              child: Icon(
                Icons.more_vert_rounded,
                size: 18,
                color: isDark ? Colors.white70 : Colors.black54,
              ),
            ),
          ),
        ),
      );
    }
  }

  Widget checkBoxOrActionMoreLandscape(Peer peer, {required bool isTile}) {
    final PeerTabModel peerTabModel = Provider.of(context);
    final selected = peerTabModel.isPeerSelected(peer.id);
    if (peerTabModel.multiSelectionMode) {
      final icon = selected
          ? Icon(
              Icons.check_box,
              color: MyTheme.accent,
            )
          : Icon(Icons.check_box_outline_blank);
      final checkbox = isWebDesktop
          ? Semantics(
              container: true,
              label: formatID(peer.id),
              checked: selected,
              onTap: () => peerTabModel.select(peer),
              child: icon)
          : icon;
      bool last = peerTabModel.isShiftDown && peer.id == peerTabModel.lastId;
      double right = isTile ? 4 : 0;
      if (last) {
        return Container(
          decoration: BoxDecoration(
              border: Border.all(color: MyTheme.accent, width: 1)),
          child: checkbox,
        ).marginOnly(right: right);
      } else {
        return checkbox.marginOnly(right: right);
      }
    } else {
      return isWebDesktop ? _actionMoreWeb(peer) : _actionMore(peer);
    }
  }

  void _updateDesktopMenuPosition(BuildContext btnContext, [Offset? fallbackPointer]) {
    final cardBox = context.findRenderObject() as RenderBox?;
    if (cardBox != null && cardBox.hasSize) {
      final cardRect = cardBox.localToGlobal(Offset.zero) & cardBox.size;
      final x = cardRect.left;
      final y = cardRect.bottom + 3.0;
      _menuPos = RelativeRect.fromLTRB(x, y, x, y);
    } else {
      final btnBox = btnContext.findRenderObject() as RenderBox?;
      if (btnBox != null && btnBox.hasSize) {
        final btnRect = btnBox.localToGlobal(Offset.zero) & btnBox.size;
        final x = btnRect.left;
        final y = btnRect.bottom + 6.0;
        _menuPos = RelativeRect.fromLTRB(x, y, x, y);
      } else if (fallbackPointer != null) {
        final x = fallbackPointer.dx;
        final y = fallbackPointer.dy;
        _menuPos = RelativeRect.fromLTRB(x, y, x, y);
      }
    }
  }

  Widget _actionMore(Peer peer) => Builder(
        builder: (btnContext) => Listener(
          onPointerDown: (e) {
            _updateDesktopMenuPosition(btnContext, e.position);
          },
          onPointerUp: (_) {
            _updateDesktopMenuPosition(btnContext);
            _showPeerMenu(peer.id);
          },
          child: build_more(btnContext),
        ),
      );

  Widget _actionMoreWeb(Peer peer) => Semantics(
      container: true,
      button: true,
      label: translate('More'),
      child: Builder(
          builder: (btnContext) => build_more(btnContext, onTap: () {
                _updateDesktopMenuPosition(btnContext);
                _showPeerMenu(peer.id);
              })));

  bool _shouldBuildPasswordIcon(Peer peer) {
    if (gFFI.peerTabModel.currentTab != PeerTabIndex.ab.index) return false;
    if (gFFI.abModel.current.isPersonal()) return false;
    return peer.password.isNotEmpty;
  }

  /// Show the peer menu and handle user's choice.
  /// User might remove the peer or send a file to the peer.
  void _showPeerMenu(String id) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final items = _preloadedItems ?? await super.widget.popupMenuEntryBuilder(context);
    _preloadMenu();
    await mod_menu.showMenu(
      context: context,
      position: _menuPos,
      items: items,
      elevation: 20,
      constraints: BoxConstraints(
        minWidth: 160,
        maxWidth: isMobile ? 245 : 280,
        maxHeight: isMobile ? 350 : 210,
      ),
      color: isDark ? const Color(0xEB181B22) : const Color(0xF4FFFFFF),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isDark ? const Color(0x28FFFFFF) : const Color(0x18000000),
          width: 1.0,
        ),
      ),
      menuWrapper: (child) => ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: child,
        ),
      ),
    );
  }

  @override
  bool get wantKeepAlive => true;
}

abstract class BasePeerCard extends StatelessWidget {
  final Peer peer;
  final PeerTabIndex tab;
  final EdgeInsets? menuPadding;

  BasePeerCard(
      {required this.peer, required this.tab, this.menuPadding, Key? key})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    return _PeerCard(
      peer: peer,
      tab: tab,
      connect: (BuildContext context, String id) =>
          connectInPeerTab(context, peer, tab),
      popupMenuEntryBuilder: _buildPopupMenuEntry,
    );
  }

  Future<List<mod_menu.PopupMenuEntry<String>>> _buildPopupMenuEntry(
          BuildContext context) async =>
      (await _buildMenuItems(context))
          .map((e) => e.build(
              context,
              MenuConfig(
                  commonColor: CustomPopupMenuTheme.commonColor,
                  height: isMobile ? 28.0 : CustomPopupMenuTheme.height,
                  dividerHeight: isMobile ? 4.0 : CustomPopupMenuTheme.dividerHeight)))
          .expand((i) => i)
          .toList();

  @protected
  Future<List<MenuEntryBase<String>>> _buildMenuItems(BuildContext context);

  @protected
  Future<List<MenuEntryBase<String>>> _buildConnectionMenuItems(
      BuildContext context) async {
    final List<MenuEntryBase<String>> menuItems = [
      _connectAction(context),
      _transferFileAction(context),
      _viewCameraAction(context),
      _terminalAction(context),
    ];

    if (peer.platform == kPeerPlatformWindows) {
      menuItems.add(_terminalRunAsAdminAction(context));
    }

    if (isDesktop && peer.platform != kPeerPlatformAndroid) {
      menuItems.add(_tcpTunnelingAction(context));
    }
    if (isWindows && peer.platform == kPeerPlatformWindows) {
      menuItems.add(_rdpAction(context, peer.id));
    }
    menuItems.add(MenuEntryDivider<String>());
    // menuItems.add(await _openNewConnInOptAction(peer.id));
    if (!isWeb) {
      menuItems.add(await _forceAlwaysRelayAction(peer.id));
    }
    return menuItems;
  }

  TextStyle _menuTextStyle(BuildContext context, {bool isDelete = false}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isDelete) {
      return const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: Color(0xFFEF4444),
        letterSpacing: 0.2,
      );
    }
    return TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w500,
      color: isDark ? const Color(0xFFF1F5F9) : const Color(0xFF1E293B),
      letterSpacing: 0.2,
    );
  }

  Widget _buildMenuTrailing(BuildContext context,
      {IconData? mobileIcon, Color? iconColor, bool isDelete = false}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: 20,
      height: 20,
      child: Center(
        child: Icon(
          Icons.keyboard_double_arrow_right_rounded,
          size: 14,
          color: isDelete
              ? const Color(0xFFF87171)
              : (isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8)),
        ),
      ),
    );
  }

  MenuEntryButton<String> _connectCommonAction(
    BuildContext context,
    String title, {
    bool isFileTransfer = false,
    bool isViewCamera = false,
    bool isTcpTunneling = false,
    bool isRDP = false,
    bool isTerminal = false,
    bool isTerminalRunAsAdmin = false,
    String loginMethod = '',
    IconData? icon,
  }) {
    return MenuEntryButton<String>(
      childBuilder: (TextStyle? style) => Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: _menuTextStyle(context),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          _buildMenuTrailing(context, mobileIcon: icon),
        ],
      ),
      proc: () {
        if (isTerminalRunAsAdmin) {
          setEnvTerminalAdmin();
        }
        connectInPeerTab(
          context,
          peer,
          tab,
          isFileTransfer: isFileTransfer,
          isViewCamera: isViewCamera,
          isTcpTunneling: isTcpTunneling,
          isRDP: isRDP,
          isTerminal: isTerminal || isTerminalRunAsAdmin,
          loginMethod: loginMethod,
        );
      },
      padding: menuPadding,
      dismissOnClicked: true,
    );
  }

  MenuEntryBase<String> _requestApprovalAction(BuildContext context) {
    MenuEntryButton<String> action(String title,
            {bool isFileTransfer = false,
            bool isViewCamera = false,
            bool isTcpTunneling = false,
            bool isRDP = false,
            bool isTerminal = false,
            bool isTerminalRunAsAdmin = false,
            IconData? icon}) =>
        _connectCommonAction(
          context,
          isTerminal || isTerminalRunAsAdmin
              ? '${translate(title)} (beta)'
              : translate(title),
          isFileTransfer: isFileTransfer,
          isViewCamera: isViewCamera,
          isTcpTunneling: isTcpTunneling,
          isRDP: isRDP,
          isTerminal: isTerminal,
          isTerminalRunAsAdmin: isTerminalRunAsAdmin,
          loginMethod: 'request-approval',
          icon: icon,
        );

    return MenuEntrySubMenu<String>(
      text: translate('Request approval'),
      dismissParentOnCanceled: true,
      arrowScale: 1.0,
      padding: menuPadding,
      entries: [
        action('Connect', icon: Icons.bolt_rounded),
        action('Transfer file', isFileTransfer: true, icon: Icons.swap_horiz_rounded),
        action('View camera', isViewCamera: true, icon: Icons.videocam_outlined),
        action('Terminal', isTerminal: true, icon: Icons.terminal_rounded),
        if (peer.platform == kPeerPlatformWindows)
          action('Terminal (Run as administrator)',
              isTerminalRunAsAdmin: true,
              icon: Icons.admin_panel_settings_outlined),
        if (isDesktop && peer.platform != kPeerPlatformAndroid)
          action('TCP tunneling',
              isTcpTunneling: true, icon: Icons.alt_route_rounded),
        if (isWindows && peer.platform == kPeerPlatformWindows)
          action('RDP', isRDP: true, icon: Icons.desktop_windows_outlined),
      ],
    );
  }

  @protected
  MenuEntryBase<String> _connectAction(BuildContext context) {
    return _connectCommonAction(
      context,
      peer.alias.isEmpty
          ? translate('Connect')
          : '${translate('Connect')} ${peer.id}',
      icon: Icons.bolt_rounded,
    );
  }

  @protected
  MenuEntryBase<String> _transferFileAction(BuildContext context) {
    return _connectCommonAction(
      context,
      translate('Transfer file'),
      isFileTransfer: true,
      icon: Icons.swap_horiz_rounded,
    );
  }

  @protected
  MenuEntryBase<String> _viewCameraAction(BuildContext context) {
    return _connectCommonAction(
      context,
      translate('View camera'),
      isViewCamera: true,
      icon: Icons.videocam_outlined,
    );
  }

  @protected
  MenuEntryBase<String> _terminalAction(BuildContext context) {
    return _connectCommonAction(
      context,
      '${translate('Terminal')} (beta)',
      isTerminal: true,
      icon: Icons.terminal_rounded,
    );
  }

  @protected
  MenuEntryBase<String> _terminalRunAsAdminAction(BuildContext context) {
    return _connectCommonAction(
      context,
      '${translate('Terminal (Run as administrator)')} (beta)',
      isTerminalRunAsAdmin: true,
      icon: Icons.admin_panel_settings_outlined,
    );
  }

  @protected
  MenuEntryBase<String> _tcpTunnelingAction(BuildContext context) {
    return _connectCommonAction(
      context,
      translate('TCP tunneling'),
      isTcpTunneling: true,
      icon: Icons.alt_route_rounded,
    );
  }

  @protected
  MenuEntryBase<String> _rdpAction(BuildContext context, String id) {
    return MenuEntryButton<String>(
      childBuilder: (TextStyle? style) => Row(
        children: [
          Expanded(
            child: Text(
              translate('RDP'),
              style: _menuTextStyle(context),
            ),
          ),
          if (isMobile) ...[
            IconButton(
              icon: const Icon(Icons.edit_rounded, size: 14),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(
                minWidth: 20,
                minHeight: 20,
              ),
              onPressed: () {
                if (Navigator.canPop(context)) {
                  Navigator.pop(context);
                }
                _rdpDialog(id);
              },
            ),
            const SizedBox(width: 4),
          ],
          _buildMenuTrailing(context, mobileIcon: Icons.desktop_windows_outlined),
        ],
      ),
      proc: () {
        connectInPeerTab(context, peer, tab, isRDP: true);
      },
      padding: menuPadding,
      dismissOnClicked: true,
    );
  }

  @protected
  MenuEntryBase<String> _wolAction(String id) {
    return MenuEntryButton<String>(
      childBuilder: (TextStyle? style) => Builder(
        builder: (context) => Row(
          children: [
            Expanded(
              child: Text(
                translate('WOL'),
                style: _menuTextStyle(context),
              ),
            ),
            _buildMenuTrailing(context, mobileIcon: Icons.power_settings_new_rounded),
          ],
        ),
      ),
      proc: () {
        bind.mainWol(id: id);
      },
      padding: menuPadding,
      dismissOnClicked: true,
    );
  }

  /// Only available on Windows.
  @protected
  MenuEntryBase<String> _createShortCutAction(String id) {
    return MenuEntryButton<String>(
      childBuilder: (TextStyle? style) => Builder(
        builder: (context) => Row(
          children: [
            Expanded(
              child: Text(
                translate('Create desktop shortcut'),
                style: _menuTextStyle(context),
              ),
            ),
            _buildMenuTrailing(context, mobileIcon: Icons.shortcut_rounded),
          ],
        ),
      ),
      proc: () {
        bind.mainCreateShortcut(id: id);
        showToast(translate('Successful'));
      },
      padding: menuPadding,
      dismissOnClicked: true,
    );
  }

  Future<MenuEntryBase<String>> _openNewConnInAction(
      String id, String label, String key) async {
    return MenuEntrySwitch<String>(
      switchType: SwitchType.scheckbox,
      text: translate(label),
      getter: () async => mainGetPeerBoolOptionSync(id, key),
      setter: (bool v) async {
        await bind.mainSetPeerOption(
            id: id, key: key, value: bool2option(key, v));
        showToast(translate('Successful'));
      },
      padding: menuPadding,
      dismissOnClicked: true,
    );
  }

  _openInTabsAction(String id) async =>
      await _openNewConnInAction(id, 'Open in New Tab', kOptionOpenInTabs);

  _openInWindowsAction(String id) async => await _openNewConnInAction(
      id, 'Open in new window', kOptionOpenInWindows);

  // ignore: unused_element
  _openNewConnInOptAction(String id) async =>
      mainGetLocalBoolOptionSync(kOptionOpenNewConnInTabs)
          ? await _openInWindowsAction(id)
          : await _openInTabsAction(id);

  @protected
  Future<bool> _isForceAlwaysRelay(String id) async {
    return option2bool(kOptionForceAlwaysRelay,
        (await bind.mainGetPeerOption(id: id, key: kOptionForceAlwaysRelay)));
  }

  @protected
  Future<MenuEntryBase<String>> _forceAlwaysRelayAction(String id) async {
    return MenuEntrySwitch<String>(
      switchType: SwitchType.scheckbox,
      text: translate('Always connect via relay'),
      getter: () async {
        return await _isForceAlwaysRelay(id);
      },
      setter: (bool v) async {
        await bind.mainSetPeerOption(
            id: id,
            key: kOptionForceAlwaysRelay,
            value: bool2option(kOptionForceAlwaysRelay, v));
        showToast(translate('Successful'));
      },
      padding: menuPadding,
      dismissOnClicked: true,
    );
  }

  @protected
  MenuEntryBase<String> _renameAction(String id) {
    return MenuEntryButton<String>(
      childBuilder: (TextStyle? style) => Builder(
        builder: (context) => Row(
          children: [
            Expanded(
              child: Text(
                translate('Rename'),
                style: _menuTextStyle(context),
              ),
            ),
            _buildMenuTrailing(context, mobileIcon: Icons.drive_file_rename_outline_rounded),
          ],
        ),
      ),
      proc: () async {
        String oldName = await _getAlias(id);
        renameDialog(
            oldName: oldName,
            onSubmit: (String newName) async {
              if (newName != oldName) {
                if (tab == PeerTabIndex.ab) {
                  await gFFI.abModel.changeAlias(id: id, alias: newName);
                  await bind.mainSetPeerAlias(id: id, alias: newName);
                } else {
                  await bind.mainSetPeerAlias(id: id, alias: newName);
                  showToast(translate('Successful'));
                  _update();
                }
              }
            });
      },
      padding: menuPadding,
      dismissOnClicked: true,
    );
  }

  @protected
  MenuEntryBase<String> _removeAction(String id) {
    return MenuEntryButton<String>(
      childBuilder: (TextStyle? style) => Builder(
        builder: (context) => Row(
          children: [
            Expanded(
              child: Text(
                translate('Delete'),
                style: _menuTextStyle(context, isDelete: true),
              ),
            ),
            _buildMenuTrailing(
              context,
              mobileIcon: Icons.delete_outline_rounded,
              isDelete: true,
            ),
          ],
        ),
      ),
      proc: () {
        onSubmit() async {
          switch (tab) {
            case PeerTabIndex.recent:
              await bind.mainRemovePeer(id: id);
              bind.mainLoadRecentPeers();
              break;
            case PeerTabIndex.fav:
              final favs = (await bind.mainGetFav()).toList();
              if (favs.remove(id)) {
                await bind.mainStoreFav(favs: favs);
                bind.mainLoadFavPeers();
              }
              break;
            case PeerTabIndex.lan:
              await bind.mainRemoveDiscovered(id: id);
              bind.mainLoadLanPeers();
              break;
            case PeerTabIndex.ab:
              await gFFI.abModel.deletePeers([id]);
              break;
            case PeerTabIndex.group:
              break;
          }
          if (tab != PeerTabIndex.ab) {
            showToast(translate('Successful'));
          }
        }

        deleteConfirmDialog(onSubmit,
            '${translate('Delete')} "${peer.alias.isEmpty ? formatID(peer.id) : peer.alias}"?');
      },
      padding: menuPadding,
      dismissOnClicked: true,
    );
  }

  @protected
  MenuEntryBase<String> _unrememberPasswordAction(String id) {
    return MenuEntryButton<String>(
      childBuilder: (TextStyle? style) => Builder(
        builder: (context) => Row(
          children: [
            Expanded(
              child: Text(
                translate('Forget Password'),
                style: _menuTextStyle(context),
              ),
            ),
            _buildMenuTrailing(context, mobileIcon: Icons.lock_reset_rounded),
          ],
        ),
      ),
      proc: () async {
        bool succ = await gFFI.abModel.changePersonalHashPassword(id, '');
        await bind.mainForgetPassword(id: id);
        if (succ) {
          showToast(translate('Successful'));
        } else {
          if (tab.index == PeerTabIndex.ab.index) {
            BotToast.showText(
                contentColor: Colors.red, text: translate("Failed"));
          }
        }
      },
      padding: menuPadding,
      dismissOnClicked: true,
    );
  }

  @protected
  MenuEntryBase<String> _addFavAction(String id) {
    return MenuEntryButton<String>(
      childBuilder: (TextStyle? style) => Builder(
        builder: (context) => Row(
          children: [
            Expanded(
              child: Text(
                translate('Add to Favorites'),
                style: _menuTextStyle(context),
              ),
            ),
            _buildMenuTrailing(
              context,
              mobileIcon: Icons.star_outline_rounded,
              iconColor: const Color(0xFFFFB703),
            ),
          ],
        ),
      ),
      proc: () {
        () async {
          final favs = (await bind.mainGetFav()).toList();
          if (!favs.contains(id)) {
            favs.add(id);
            await bind.mainStoreFav(favs: favs);
          }
          showToast(translate('Successful'));
        }();
      },
      padding: menuPadding,
      dismissOnClicked: true,
    );
  }

  @protected
  MenuEntryBase<String> _rmFavAction(
      String id, Future<void> Function() reloadFunc) {
    return MenuEntryButton<String>(
      childBuilder: (TextStyle? style) => Builder(
        builder: (context) => Row(
          children: [
            Expanded(
              child: Text(
                translate('Remove from Favorites'),
                style: _menuTextStyle(context),
              ),
            ),
            _buildMenuTrailing(
              context,
              mobileIcon: Icons.star_rounded,
              iconColor: const Color(0xFFFFB703),
            ),
          ],
        ),
      ),
      proc: () {
        () async {
          final favs = (await bind.mainGetFav()).toList();
          if (favs.remove(id)) {
            await bind.mainStoreFav(favs: favs);
            await reloadFunc();
          }
          showToast(translate('Successful'));
        }();
      },
      padding: menuPadding,
      dismissOnClicked: true,
    );
  }

  @protected
  MenuEntryBase<String> _addToAb(Peer peer) {
    return MenuEntryButton<String>(
      childBuilder: (TextStyle? style) => Builder(
        builder: (context) => Row(
          children: [
            Expanded(
              child: Text(
                translate('Add to address book'),
                style: _menuTextStyle(context),
              ),
            ),
            _buildMenuTrailing(
              context,
              mobileIcon: Icons.bookmark_add_outlined,
            ),
          ],
        ),
      ),
      proc: () {
        () async {
          addPeersToAbDialog([Peer.copy(peer)]);
        }();
      },
      padding: menuPadding,
      dismissOnClicked: true,
    );
  }

  @protected
  Future<String> _getAlias(String id) async =>
      await bind.mainGetPeerOption(id: id, key: 'alias');

  @protected
  void _update();
}

class RecentPeerCard extends BasePeerCard {
  RecentPeerCard({required Peer peer, EdgeInsets? menuPadding, Key? key})
      : super(
            peer: peer,
            tab: PeerTabIndex.recent,
            menuPadding: menuPadding,
            key: key);

  @override
  @override
  Future<List<MenuEntryBase<String>>> _buildMenuItems(
      BuildContext context) async {
    final results = await Future.wait([
      bind.mainGetFav(),
      bind.mainPeerHasPassword(id: peer.id),
      _buildConnectionMenuItems(context),
    ]);
    final List favs = (results[0] as List).toList();
    final bool hasPassword = results[1] as bool;
    final menuItems = results[2] as List<MenuEntryBase<String>>;

    menuItems.add(MenuEntryDivider());
    if (isWindows) {
      menuItems.add(_createShortCutAction(peer.id));
    }
    if (isMobile || isDesktop || isWebDesktop) {
      menuItems.add(_renameAction(peer.id));
    }
    if (hasPassword) {
      menuItems.add(_unrememberPasswordAction(peer.id));
    }

    if (!favs.contains(peer.id)) {
      menuItems.add(_addFavAction(peer.id));
    } else {
      menuItems.add(_rmFavAction(peer.id, () async {}));
    }

    if (gFFI.userModel.userName.isNotEmpty) {
      menuItems.add(_addToAb(peer));
    }

    menuItems.add(MenuEntryDivider());
    menuItems.add(_removeAction(peer.id));
    return menuItems;
  }

  @protected
  @override
  void _update() => bind.mainLoadRecentPeers();
}

class FavoritePeerCard extends BasePeerCard {
  FavoritePeerCard({required Peer peer, EdgeInsets? menuPadding, Key? key})
      : super(
            peer: peer,
            tab: PeerTabIndex.fav,
            menuPadding: menuPadding,
            key: key);

  @override
  Future<List<MenuEntryBase<String>>> _buildMenuItems(
      BuildContext context) async {
    final results = await Future.wait([
      bind.mainPeerHasPassword(id: peer.id),
      _buildConnectionMenuItems(context),
    ]);
    final bool hasPassword = results[0] as bool;
    final menuItems = results[1] as List<MenuEntryBase<String>>;

    menuItems.add(MenuEntryDivider());
    if (isWindows) {
      menuItems.add(_createShortCutAction(peer.id));
    }
    if (isMobile || isDesktop || isWebDesktop) {
      menuItems.add(_renameAction(peer.id));
    }
    if (hasPassword) {
      menuItems.add(_unrememberPasswordAction(peer.id));
    }
    menuItems.add(_rmFavAction(peer.id, () async {
      await bind.mainLoadFavPeers();
    }));

    if (gFFI.userModel.userName.isNotEmpty) {
      menuItems.add(_addToAb(peer));
    }

    menuItems.add(MenuEntryDivider());
    menuItems.add(_removeAction(peer.id));
    return menuItems;
  }

  @protected
  @override
  void _update() => bind.mainLoadFavPeers();
}

class DiscoveredPeerCard extends BasePeerCard {
  DiscoveredPeerCard({required Peer peer, EdgeInsets? menuPadding, Key? key})
      : super(
            peer: peer,
            tab: PeerTabIndex.lan,
            menuPadding: menuPadding,
            key: key);

  @override
  Future<List<MenuEntryBase<String>>> _buildMenuItems(
      BuildContext context) async {
    final List favs = (await bind.mainGetFav()).toList();

    final menuItems = await _buildConnectionMenuItems(context);
    menuItems.add(MenuEntryDivider());
    menuItems.add(_wolAction(peer.id));
    if (isWindows) {
      menuItems.add(_createShortCutAction(peer.id));
    }

    if (!favs.contains(peer.id)) {
      menuItems.add(_addFavAction(peer.id));
    } else {
      menuItems.add(_rmFavAction(peer.id, () async {}));
    }

    if (gFFI.userModel.userName.isNotEmpty) {
      menuItems.add(_addToAb(peer));
    }

    menuItems.add(MenuEntryDivider());
    menuItems.add(_removeAction(peer.id));
    return menuItems;
  }

  @protected
  @override
  void _update() => bind.mainLoadLanPeers();
}

class AddressBookPeerCard extends BasePeerCard {
  AddressBookPeerCard({required Peer peer, EdgeInsets? menuPadding, Key? key})
      : super(
            peer: peer,
            tab: PeerTabIndex.ab,
            menuPadding: menuPadding,
            key: key);

  @override
  Future<List<MenuEntryBase<String>>> _buildMenuItems(
      BuildContext context) async {
    final menuItems = await _buildConnectionMenuItems(context);
    menuItems.add(MenuEntryDivider());
    if (isWindows) {
      menuItems.add(_createShortCutAction(peer.id));
    }
    if (gFFI.abModel.current.canWrite()) {
      if (isMobile || isDesktop || isWebDesktop) {
        menuItems.add(_renameAction(peer.id));
      }
      if (gFFI.abModel.current.isPersonal() && peer.hash.isNotEmpty) {
        menuItems.add(_unrememberPasswordAction(peer.id));
      }
      if (!gFFI.abModel.current.isPersonal()) {
        menuItems.add(_changeSharedAbPassword());
      }
      if (gFFI.abModel.currentAbTags.isNotEmpty) {
        menuItems.add(_editTagAction(peer.id));
      }
      menuItems.add(_editNoteAction(peer.id));
    }
    final addressbooks = gFFI.abModel.addressBooksCanWrite();
    if (gFFI.peerTabModel.currentTab == PeerTabIndex.ab.index) {
      addressbooks.remove(gFFI.abModel.currentName.value);
    }
    if (addressbooks.isNotEmpty) {
      menuItems.add(_addToAb(peer));
    }
    menuItems.add(_existIn());
    if (gFFI.abModel.current.canWrite()) {
      menuItems.add(MenuEntryDivider());
      menuItems.add(_removeAction(peer.id));
    }
    return menuItems;
  }

  // address book does not need to update
  @protected
  @override
  void _update() =>
      {}; //gFFI.abModel.pullAb(force: ForcePullAb.current, quiet: true);

  @protected
  MenuEntryBase<String> _editTagAction(String id) {
    return MenuEntryButton<String>(
      childBuilder: (TextStyle? style) => Builder(
        builder: (context) => Row(
          children: [
            Expanded(
              child: Text(
                translate('Edit Tag'),
                style: _menuTextStyle(context),
              ),
            ),
            _buildMenuTrailing(context, mobileIcon: Icons.label_outline_rounded),
          ],
        ),
      ),
      proc: () {
        editAbTagDialog(gFFI.abModel.getPeerTags(id), (selectedTag) async {
          await gFFI.abModel.changeTagForPeers([id], selectedTag);
        });
      },
      padding: super.menuPadding,
      dismissOnClicked: true,
    );
  }

  @protected
  MenuEntryBase<String> _editNoteAction(String id) {
    return MenuEntryButton<String>(
      childBuilder: (TextStyle? style) => Builder(
        builder: (context) => Row(
          children: [
            Expanded(
              child: Text(
                translate('Edit note'),
                style: _menuTextStyle(context),
              ),
            ),
            _buildMenuTrailing(context, mobileIcon: Icons.edit_note_rounded),
          ],
        ),
      ),
      proc: () {
        editAbPeerNoteDialog(id);
      },
      padding: super.menuPadding,
      dismissOnClicked: true,
    );
  }

  @protected
  @override
  Future<String> _getAlias(String id) async =>
      gFFI.abModel.find(id)?.alias ?? '';

  MenuEntryBase<String> _changeSharedAbPassword() {
    return MenuEntryButton<String>(
      childBuilder: (TextStyle? style) => Text(
        translate(
            peer.password.isEmpty ? 'Set shared password' : 'Change Password'),
        style: style,
      ),
      proc: () {
        setSharedAbPasswordDialog(gFFI.abModel.currentName.value, peer);
      },
      padding: super.menuPadding,
      dismissOnClicked: true,
    );
  }

  MenuEntryBase<String> _existIn() {
    final names = gFFI.abModel.idExistIn(peer.id);
    final text = names.join(', ');
    return MenuEntryButton<String>(
      childBuilder: (TextStyle? style) => Text(
        translate('Exist in'),
        style: style,
      ),
      proc: () {
        gFFI.dialogManager.show((setState, close, context) {
          return CustomAlertDialog(
            title: Text(translate('Exist in')),
            content: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Text(text)]),
            actions: [
              dialogButton(
                "OK",
                icon: Icon(Icons.done_rounded),
                onPressed: close,
              ),
            ],
            onSubmit: close,
            onCancel: close,
          );
        });
      },
      padding: super.menuPadding,
      dismissOnClicked: true,
    );
  }
}

class MyGroupPeerCard extends BasePeerCard {
  MyGroupPeerCard({required Peer peer, EdgeInsets? menuPadding, Key? key})
      : super(
            peer: peer,
            tab: PeerTabIndex.group,
            menuPadding: menuPadding,
            key: key);

  @override
  Future<List<MenuEntryBase<String>>> _buildMenuItems(
      BuildContext context) async {
    final menuItems = await _buildConnectionMenuItems(context);
    if (isWindows || gFFI.userModel.userName.isNotEmpty) {
      menuItems.add(MenuEntryDivider());
    }
    if (isWindows) {
      menuItems.add(_createShortCutAction(peer.id));
    }
    // menuItems.add(MenuEntryDivider());
    // menuItems.add(_renameAction(peer.id));
    // if (await bind.mainPeerHasPassword(id: peer.id)) {
    //   menuItems.add(_unrememberPasswordAction(peer.id));
    // }
    if (gFFI.userModel.userName.isNotEmpty) {
      menuItems.add(_addToAb(peer));
    }
    return menuItems;
  }

  @protected
  @override
  void _update() => gFFI.groupModel.pull();
}

void _rdpDialog(String id) async {
  final maxLength = bind.mainMaxEncryptLen();
  final port = await bind.mainGetPeerOption(id: id, key: 'rdp_port');
  final username = await bind.mainGetPeerOption(id: id, key: 'rdp_username');
  final portController = TextEditingController(text: port);
  final userController = TextEditingController(text: username);
  final passwordController = TextEditingController(
      text: await bind.mainGetPeerOption(id: id, key: 'rdp_password'));
  RxBool secure = true.obs;

  gFFI.dialogManager.show((setState, close, context) {
    submit() async {
      String port = portController.text.trim();
      String username = userController.text;
      String password = passwordController.text;
      await bind.mainSetPeerOption(id: id, key: 'rdp_port', value: port);
      await bind.mainSetPeerOption(
          id: id, key: 'rdp_username', value: username);
      await bind.mainSetPeerOption(
          id: id, key: 'rdp_password', value: password);
      showToast(translate('Successful'));
      close();
    }

    return CustomAlertDialog(
      title: Text(translate('RDP Settings')),
      content: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 500),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                isDesktop
                    ? ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 140),
                        child: Text(
                          "${translate('Port')}:",
                          textAlign: TextAlign.right,
                        ).marginOnly(right: 10))
                    : SizedBox.shrink(),
                Expanded(
                  child: TextField(
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(
                          r'^([0-9]|[1-9]\d|[1-9]\d{2}|[1-9]\d{3}|[1-5]\d{4}|6[0-4]\d{3}|65[0-4]\d{2}|655[0-2]\d|6553[0-5])$'))
                    ],
                    decoration: InputDecoration(
                        labelText: isDesktop ? null : translate('Port'),
                        hintText: '3389'),
                    controller: portController,
                    autofocus: true,
                  ).workaroundFreezeLinuxMint(),
                ),
              ],
            ).marginOnly(bottom: isDesktop ? 8 : 0),
            Obx(() => Row(
                  children: [
                    stateGlobal.isPortrait.isFalse
                        ? ConstrainedBox(
                            constraints: const BoxConstraints(minWidth: 140),
                            child: Text(
                              "${translate('Username')}:",
                              textAlign: TextAlign.right,
                            ).marginOnly(right: 10))
                        : SizedBox.shrink(),
                    Expanded(
                      child: TextField(
                        decoration: InputDecoration(
                            labelText:
                                isDesktop ? null : translate('Username')),
                        controller: userController,
                      ).workaroundFreezeLinuxMint(),
                    ),
                  ],
                ).marginOnly(bottom: stateGlobal.isPortrait.isFalse ? 8 : 0)),
            Obx(() => Row(
                  children: [
                    stateGlobal.isPortrait.isFalse
                        ? ConstrainedBox(
                            constraints: const BoxConstraints(minWidth: 140),
                            child: Text(
                              "${translate('Password')}:",
                              textAlign: TextAlign.right,
                            ).marginOnly(right: 10))
                        : SizedBox.shrink(),
                    Expanded(
                      child: Obx(() => TextField(
                            obscureText: secure.value,
                            maxLength: maxLength,
                            decoration: InputDecoration(
                                labelText:
                                    isDesktop ? null : translate('Password'),
                                suffixIcon: IconButton(
                                    onPressed: () =>
                                        secure.value = !secure.value,
                                    icon: Icon(secure.value
                                        ? Icons.visibility_off
                                        : Icons.visibility))),
                            controller: passwordController,
                          ).workaroundFreezeLinuxMint()),
                    ),
                  ],
                ))
          ],
        ),
      ),
      actions: [
        dialogButton("Cancel", onPressed: close, isOutline: true),
        dialogButton("OK", onPressed: submit),
      ],
      onSubmit: submit,
      onCancel: close,
    );
  });
}

Widget getOnline(double rightPadding, bool online) {
  return Tooltip(
      message: translate(online ? 'Online' : 'Offline'),
      waitDuration: const Duration(seconds: 1),
      child: Padding(
          padding: EdgeInsets.fromLTRB(0, 0, rightPadding, 0),
          child: Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: online ? const Color(0xFF22C55E) : kColorWarn,
              boxShadow: online
                  ? const [
                      BoxShadow(
                        color: Color(0x8022C55E),
                        blurRadius: 4,
                        spreadRadius: 0.5,
                      )
                    ]
                  : null,
            ),
          )));
}

Widget build_more(BuildContext context,
    {bool invert = false, VoidCallback? onTap}) {
  final RxBool hover = false.obs;
  final button = InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap ?? () {},
      onHover: (value) => hover.value = value,
      child: Obx(() => CircleAvatar(
          radius: 14,
          backgroundColor: hover.value
              ? (invert
                  ? Theme.of(context).colorScheme.background
                  : Theme.of(context).scaffoldBackgroundColor)
              : (invert
                  ? Theme.of(context).scaffoldBackgroundColor
                  : Theme.of(context).colorScheme.background),
          child: Icon(Icons.more_vert,
              size: 18,
              color: hover.value
                  ? Theme.of(context).textTheme.titleLarge?.color
                  : Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.color
                      ?.withOpacity(0.5)))));
  if (onTap == null) return button;
  // Serial taps preserve cancellation without waiting for the card's double tap.
  return RawGestureDetector(
      excludeFromSemantics: true,
      gestures: {
        SerialTapGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<SerialTapGestureRecognizer>(
                () => SerialTapGestureRecognizer(
                    allowedButtonsFilter: (buttons) =>
                        buttons == kPrimaryButton),
                (recognizer) => recognizer.onSerialTapUp = (_) => onTap()),
      },
      child: button);
}

class TagPainter extends CustomPainter {
  final double radius;
  late final List<Color> colors;

  TagPainter({required this.radius, required List<Color> colors}) {
    this.colors = colors.reversed.toList();
  }

  @override
  void paint(Canvas canvas, Size size) {
    double x = 0;
    double y = radius;
    for (int i = 0; i < colors.length; i++) {
      Paint paint = Paint();
      paint.color = colors[i];
      x -= radius + 1;
      if (i == colors.length - 1) {
        canvas.drawCircle(Offset(x, y), radius, paint);
      } else {
        Path path = Path();
        path.addArc(Rect.fromCircle(center: Offset(x, y), radius: radius),
            math.pi * 4 / 3, math.pi * 4 / 3);
        path.addArc(
            Rect.fromCircle(center: Offset(x - radius, y), radius: radius),
            math.pi * 5 / 3,
            math.pi * 2 / 3);
        path.fillType = PathFillType.evenOdd;
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) {
    return true;
  }
}

void connectInPeerTab(BuildContext context, Peer peer, PeerTabIndex tab,
    {bool isFileTransfer = false,
    bool isViewCamera = false,
    bool isTcpTunneling = false,
    bool isRDP = false,
    bool isTerminal = false,
    String loginMethod = ''}) async {
  var password = '';
  bool isSharedPassword = false;
  if (tab == PeerTabIndex.ab) {
    // If recent peer's alias is empty, set it to ab's alias
    // Because the platform is not set, it may not take effect, but it is more important not to display if the connection is not successful
    if (peer.alias.isNotEmpty &&
        (await bind.mainGetPeerOption(id: peer.id, key: "alias")).isEmpty) {
      await bind.mainSetPeerAlias(
        id: peer.id,
        alias: peer.alias,
      );
    }
    if (!gFFI.abModel.current.isPersonal()) {
      if (peer.password.isNotEmpty) {
        password = peer.password;
        isSharedPassword = true;
      }
      if (password.isEmpty) {
        final abPassword = gFFI.abModel.getdefaultSharedPassword();
        if (abPassword != null) {
          password = abPassword;
          isSharedPassword = true;
        }
      }
    }
  }
  connect(context, peer.id,
      loginMethod: loginMethod,
      password: password,
      isSharedPassword: isSharedPassword,
      isFileTransfer: isFileTransfer,
      isTerminal: isTerminal,
      isViewCamera: isViewCamera,
      isTcpTunneling: isTcpTunneling,
      isRDP: isRDP);
}
