# ABOUTME: CPAN dependency specification for the SoN distribution.
# ABOUTME: Requires perl 5.44.0 for feature class and modern builtins.

requires 'perl', '5.044000';
requires 'B';
# -MO=SoN,sereal writes the wire as a Sereal document.
requires 'Sereal::Encoder', '5.0';

on 'build' => sub {
    requires 'Module::Build', '0.42';
};

on 'test' => sub {
    requires 'Test2::V0';
    # t/render-wire-yaml.t reads the corpus YAML back to prove it is the wire.
    requires 'YAML::PP';
    # t/wire-is-a-plain-sereal-document.t reads the Sereal wire back.
    requires 'Sereal::Decoder', '5.0';
};
