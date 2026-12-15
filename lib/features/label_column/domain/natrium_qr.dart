enum NatriumQrField {
  product('제품명'),
  sodium('나트륨mg'),
  serving('제공량'),
  comparison('비교표준값'),
  producer('제조원'),
  productType('제품유형');

  const NatriumQrField(this.label);

  final String label;
}

typedef NatriumQrLink = ({String name, String keyword});

const natriumQrMissingLinksMessage = '초기화되지 않은 나트륨 정보가 있습니다!';
const natriumQrMaxSerializedLength = 200;
const natriumQrLengthMessage = '나트륨 조합은 200자 이내로 설정하세요.';

String natriumQrKeyword(String keyword) =>
    keyword.trim().replaceFirst(RegExp(r'^#'), '');

bool natriumQrItemNameKeyword(String keyword) =>
    keyword == 'ITEMNAME' || keyword == '품목';

Map<NatriumQrField, NatriumQrLink> parseNatriumQrLinks(String serialized) {
  final records = serialized.split('/');
  if (records.last.isEmpty) records.removeLast();
  if (records.length != NatriumQrField.values.length) return {};
  final links = <NatriumQrField, NatriumQrLink>{};
  for (final field in NatriumQrField.values) {
    final record = records[field.index].replaceFirst(RegExp(r'-$'), '');
    final separator = record.indexOf('-');
    if (separator <= 0) continue;
    final name = record.substring(0, separator).trim();
    final keyword = record.substring(separator + 1).trim();
    if (name.isNotEmpty && natriumQrKeyword(keyword).isNotEmpty) {
      links[field] = (name: name, keyword: keyword);
    }
  }
  return links;
}

String serializeNatriumQrLinks(Map<NatriumQrField, NatriumQrLink> links) => [
  for (final field in NatriumQrField.values)
    '${links[field]!.name}-${links[field]!.keyword}-/',
].join();

String natriumQrUrl(String Function(NatriumQrField field) value) {
  final sodium =
      BigInt.tryParse(value(NatriumQrField.sodium).trim()) ?? BigInt.zero;
  final comparison =
      BigInt.tryParse(value(NatriumQrField.comparison).trim()) ?? BigInt.zero;
  final rate = comparison == BigInt.zero
      ? ''
      : '${sodium * BigInt.from(100) ~/ comparison}';
  return 'http://www.itsng.co.kr/na3.php'
      '?i=${_legacyUriValue(value(NatriumQrField.product))}'
      '&p=${_legacyUriValue(value(NatriumQrField.producer))}'
      '&n=$sodium'
      '&t=${_legacyUriValue(value(NatriumQrField.serving))}'
      '&nn=$rate'
      '&it=${Uri.encodeComponent(value(NatriumQrField.productType))}';
}

String _legacyUriValue(String value) =>
    Uri.encodeComponent(value).replaceAll('%26', '%09');
