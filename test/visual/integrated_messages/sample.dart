// 仅复用已获许可的本地头像，出处见相邻目录 message_review/avatars/SOURCES.md。
const avatarDirectory = 'test/visual/message_review/avatars';
const selfId = 10001;
const firstChat = 21;
const oldestMessage = '周六晚上有空吗？';
const lastMessage = '那就六点半，图书馆门口见。';
const firstReply = '活动中心三楼有通宵自习室，东边靠窗的座位还有插座。';
const firstPost = '晚上十点以后还能去哪儿自习？';

typedef RowData = Map<String, dynamic>;

RowData profile(int id, String name) => {
  'user_id': id,
  'user_display_id': name,
  'avatar_asset': '$avatarDirectory/$id.jpg',
};

RowData sampleMailbox() {
  final now = DateTime.now().toUtc();
  String time(int minutes) =>
      now.subtract(Duration(minutes: minutes)).toIso8601String();

  RowData thread(
    int id,
    int peer,
    String name,
    int minutes,
    String latest, {
    bool request = false,
    bool muted = false,
    int unread = 0,
  }) {
    final dialogue = [
      if (id == firstChat) ...[
        (peer, oldestMessage, 1840),
        (selfId, '六点以后都可以，怎么啦？', 1835),
        (peer, '想约你一起去老礼堂看电影，明天把场次发给你。', 1833),
        (selfId, '好呀，等你消息。', 1830),
        (peer, '你看到周六影展的海报了吗？', 64),
        (selfId, '看到了！想去看那场关于城市的纪录片。', 61),
        (peer, '我也想看，刚好还有两张票。', 59),
        (selfId, '好呀，开场前要不要先去吃点东西？', 28),
        (peer, '好啊，学校东门新开了一家面馆。', 24),
        (selfId, '那就去那家！我六点下课。', 19),
        (peer, '不用着急，从教学楼走过来只要十分钟。', 8),
      ],
      (peer, latest, minutes),
    ];
    final messages = <RowData>[
      for (final (index, (sender, text, ago)) in dialogue.indexed)
        {
          'id': id * 100 + index,
          'conversation_id': id,
          'seq': index + 1,
          'sender_id': sender,
          'content': text,
          'type': 'text',
          'created_at': time(ago),
        },
    ].reversed.toList();
    return {
      'id': id,
      'peer_user_id': peer,
      'peer': profile(peer, name),
      'self': profile(selfId, '小树'),
      'status': request ? 'pending' : 'active',
      'is_request': request,
      'is_requester': false,
      'can_send': true,
      'muted': muted,
      'pinned': id == firstChat,
      'unread_count': unread,
      'last_read_seq': messages.length - unread,
      'last_seq': messages.length,
      'last_message': messages.first,
      'updated_at': messages.first['created_at'],
      'items': messages,
    };
  }

  RowData notice(
    int id,
    String category,
    int minutes,
    String title,
    String content, {
    bool read = false,
    int? postId,
    String? post,
    String? author,
  }) => {
    'id': id,
    'category': category,
    'title': title,
    'content': content,
    'created_at': time(minutes),
    'is_read': read,
    if (postId != null) 'post_id': postId,
    if (post != null) ...{
      'post_content': post,
      'comment_id': 9000 + id,
      'is_anonymous': author == null,
      'author_nickname': author,
    },
  };

  return {
    'user_id': selfId,
    'conversations': [
      thread(firstChat, 10086, '南风', 3, lastMessage, unread: 2),
      thread(22, 10247, '咸柠七', 12, '你拍的晚霞好像一杯橘子汽水！'),
      thread(
        23,
        12501,
        '周末放映室',
        26,
        '周六的影展还有空位，记得带学生证。',
        muted: true,
        unread: 1,
      ),
      thread(24, 13206, '铅笔头', 41, '线代的笔记已经补到原帖里了。'),
      thread(25, 15379, '雨停以后', 62, '我帮你在二教靠窗那排占了座。'),
      thread(26, 16822, '玻璃糖纸', 90, '砂锅搬到二楼，煎饼窗口旁边啦。'),
      thread(27, 17031, '初八', 125, '操场东门见，我带飞盘。'),
      thread(28, 18652, '一小片云', 190, '明天排练换到三楼琴房。'),
      thread(29, 19241, '夜读社', 250, '这次读书会选的是《边城》。'),
      thread(30, 20516, '青柚', 360, '论文找到了，谢谢你！'),
      thread(
        31,
        31807,
        '风筝线',
        8,
        '你好，请问周六的飞盘活动还可以报名吗？',
        request: true,
        unread: 1,
      ),
      thread(32, 36021, '山雀', 1560, '你拍的那片银杏林在哪儿呀？想去写生。', request: true),
    ],
    'system_messages': [
      notice(
        91,
        'reply',
        4,
        '你的帖子收到新回复',
        firstReply,
        postId: 82641,
        post: firstPost,
      ),
      notice(
        90,
        'reply',
        7,
        '你的帖子收到新回复',
        '二楼西边的长桌每个位置都有插座。',
        postId: 82637,
        post: '第一次去新图书馆，哪边的座位有插座呀？',
        author: '青柚',
      ),
      notice(
        89,
        'security',
        19,
        '新设备登录提醒',
        '你的账号刚刚在另一台设备上登录。如非本人操作，请及时检查已登录设备。',
      ),
      notice(
        88,
        'announcement',
        32,
        '校园摄影展今晚开放',
        '今晚 19:00，老礼堂一楼展厅将开放校园摄影展。\n\n展览以「生活在别处」为主题，展出同学们在校园内外拍摄的 60 幅作品。展厅开放至本周日，每天 9:00 至 20:00 可自由参观。',
      ),
      notice(87, 'moderation', 72, '举报处理结果', '你反馈的重复广告已处理，感谢你帮助维护社区秩序。'),
      notice(
        86,
        'reply',
        105,
        '你的帖子收到新回复',
        '可以的，周六上午我也去操场，到了发消息吧。',
        postId: 82621,
        post: '有周末一起练飞盘的同学吗？',
        read: true,
      ),
      notice(
        85,
        'moderation',
        260,
        '头像审核通过',
        '你的新头像已通过审核，现在可以在个人主页查看。',
        read: true,
      ),
      notice(
        84,
        'announcement',
        420,
        '图书馆周末开放安排',
        '本周末三楼自习区开放至 22:30，借还书服务时间不变。',
        read: true,
      ),
      notice(
        83,
        'announcement',
        920,
        '校车增开晚间班次',
        '周一至周五 21:30 增开一班从北门到生活区的校车。',
        read: true,
      ),
      notice(
        82,
        'security',
        1660,
        '设备已移除',
        '一台旧设备已从你的账号中移除，无法再使用该设备直接登录。',
        read: true,
      ),
      notice(
        81,
        'moderation',
        1930,
        '发帖审核结果',
        '你的帖子已通过审核，现在可以在广场查看。',
        read: true,
      ),
    ],
  };
}
