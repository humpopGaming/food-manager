class FactoryLabel {
  final String name;
  final String color;
  final String description;
  const FactoryLabel(this.name, this.color, this.description);
}

/// The label set from contracts/github-surface.md.
const factoryLabels = [
  FactoryLabel('factory:idea', 'c5def5', 'New idea, not yet researched'),
  FactoryLabel('factory:research-done', 'bfd4f2', 'Research brief posted — waiting for /go, /revise or /drop'),
  FactoryLabel('factory:spec-approved', '0e8a16', 'Spec approved at Gate 2'),
  FactoryLabel('factory:in-build', 'fbca04', 'Code, tests and reviews in progress'),
  FactoryLabel('factory:ready-to-merge', '1d76db', 'PR open — merge it to release'),
  FactoryLabel('factory:released', '5319e7', 'Released to the Play internal track'),
  FactoryLabel('factory:blocked', 'd93f0b', 'Stopped — see the Pipeline status comment'),
  FactoryLabel('factory:dropped', 'cccccc', 'Dropped by the maintainer'),
];
