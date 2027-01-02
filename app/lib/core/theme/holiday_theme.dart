enum HolidayTheme {
  standard('default'),
  newYear('new_year'),
  lunarNewYear('lunar_new_year');

  const HolidayTheme(this.value);
  final String value;

  static HolidayTheme parse(Object? value) => values
      .firstWhere((theme) => theme.value == value, orElse: () => standard);
}
