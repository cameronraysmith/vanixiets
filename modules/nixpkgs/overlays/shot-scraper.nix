# nixpkgs' shot-scraper does not know where nixpkgs' Playwright browsers are.
# This wraps the finished program and leaves its derivation alone, so the
# binary cache still serves it.
{ ... }:
{
  nixpkgsOverlaysByName.shot-scraper = [
    (final: prev: {
      shot-scraper = final.symlinkJoin {
        inherit (prev.shot-scraper) pname version meta;
        paths = [ prev.shot-scraper ];
        nativeBuildInputs = [ final.makeBinaryWrapper ];
        postBuild = ''
          wrapProgram $out/bin/shot-scraper \
            --set PLAYWRIGHT_BROWSERS_PATH ${final.playwright-driver.browsers} \
            --set PLAYWRIGHT_SKIP_VALIDATE_HOST_REQUIREMENTS true
        '';
      };
    })
  ];
}
