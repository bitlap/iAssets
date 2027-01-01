enum ResearchBranch {
  company('corporateActions'),
  competition('feedCompetition'),
  chips('feedChips'),
  tech('feedTech'),
  finance('feedFinance'),
  health('feedHealth'),
  energy('feedEnergy'),
  consumer('feedConsumer'),
  transport('feedTransport'),
  industry('feedIndustry'),
  central('feedCentral'),
  trade('feedTrade'),
  jobs('feedJobs'),
  policy('feedPolicy'),
  macro('exploreMacro'),
  economic('feedEconomic');

  const ResearchBranch(this.label);
  final String label;
}

typedef Json = Map<String, dynamic>;
