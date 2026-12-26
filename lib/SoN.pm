# ABOUTME: Top-level module for the SoN (Sea of Nodes) IR distribution.
# ABOUTME: Provides version and loads core components.

use v5.42.0;

package SoN;

our $VERSION = '0.01';

# (the library hands out these types: they must be there before it)
use SoN::MOP::Type;

require XSLoader;
XSLoader::load('SoN', $VERSION);

# THE PRODUCER IS MOVING TO C, a sub at a time. SoN::XS::PKG::name (C) stands
# in for PKG::name (Perl) and must answer as it does: the Perl sub is the
# answer key, kept in %SoN::XS::PERL. SON_PP=1 runs the Perl producer whole.
# Each module calls this once its own subs are compiled.
our %PERL;    # "PKG::name" -> the Perl sub replaced
*SoN::XS::PERL = \%PERL;

sub SoN::XS::overlay ($package) {
    return if $ENV{SON_PP};
    no strict 'refs';
    no warnings 'redefine';
    for my $name ( sort grep { defined &{"SoN::XS::${package}::$_"} } keys %{"SoN::XS::${package}::"} ) {
        $PERL{"${package}::$name"} = \&{"${package}::$name"};
        *{"${package}::$name"} = \&{"SoN::XS::${package}::$name"};
    }
    return;
}

1;

__END__

=head1 NAME

SoN - Sea of Nodes Intermediate Representation for Perl 5

=head1 DESCRIPTION

SoN provides a Sea of Nodes intermediate representation suitable for
representing Perl computations, along with an optree-to-SoN translator
and tools for graph comparison and rendering.

=head1 AUTHOR

Chris Prather C<chris@prather.org>

=head1 LICENSE

This is free software; you can redistribute it and/or modify it under
the same terms as the Perl 5 programming language system itself.

=cut
