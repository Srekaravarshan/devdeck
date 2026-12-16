// Local dev helper (not part of any repo): keeps ss-eui-frontend/eui-dist/nps_widget.app.bundle.js
// rebuilt on every source change. Port 5669 (the classic form dev server) serves that file straight
// from disk to the in-app widget, and `npm run start-client` never rebuilds it.
//
// Run by DevDeck (EUI → Widget watch), from the EUI frontend checkout (svc-eui-widget-watch/service.env).
// Logs: svc.sh logs eui-widget.
const path = require('path');

const root = process.cwd();
const webpack = require(require.resolve('webpack', { paths: [root] }));
const common = require(path.join(root, 'webpack.common.js'));

const config = {
  ...common,
  mode: 'development',
  devtool: 'eval-cheap-module-source-map',
  entry: { nps_widget: common.entry.nps_widget },
  watchOptions: { ignored: ['**/node_modules/**', '**/eui-dist/**'], aggregateTimeout: 500 },
};

webpack(config).watch(config.watchOptions, (err, stats) => {
  const time = new Date().toLocaleTimeString();
  if (err) {
    console.error(`[${time}] widget build failed`, err);
    return;
  }
  if (stats.hasErrors()) {
    console.error(`[${time}] widget build has errors`);
    console.error(stats.toString({ all: false, errors: true }));
    return;
  }
  console.log(`[${time}] nps_widget rebuilt in ${stats.endTime - stats.startTime} ms`);
});
