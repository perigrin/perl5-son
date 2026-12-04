# usage: run.pl JOBS FILE...   prints "name verdict why"
use v5.42.0;
use Chalk::CodeGen::Harness::AuditProbe qw(run_all);
my $jobs = shift;
my $res = run_all([@ARGV], jobs => $jobs);
printf "%-30s %-8s %s\n", $_, $res->{$_}->@* for sort keys %$res;
