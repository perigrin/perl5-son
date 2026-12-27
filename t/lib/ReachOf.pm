# ABOUTME: Loaded before B::SoN's run on a program: prints, for each method call, the subs it can reach
# ABOUTME: ("name: Pkg::sub Pkg::sub", or "name: unknown"), as the type passes leave them.
package ReachOf;
use v5.42;
use O ();    # (before it: a file loaded after B::SoN is the program's)
use B::SoN ();
no warnings 'redefine';

my $passes = \&B::SoN::_resolve_deferred_stamps;
*B::SoN::_resolve_deferred_stamps = sub ( $graphs, $classes ) {
    $passes->( $graphs, $classes );
    for my $g ( sort keys %$graphs ) {
        for my $call ( grep { $_->dispatch_kind eq 'method' } $graphs->{$g}->nodes('Call')->@* ) {
            my $subs = B::SoN::_reachable_subs( $call, $graphs );
            say STDERR join ' ', 'reach', $call->name . ':', $subs ? @$subs : 'unknown';
        }
    }
};
1;
