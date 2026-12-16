
  # #19 feat(federation): implement extended protocol adapters for Lemmy and  
  Bookwyrm (closed)                                                           
                                                                              
  @lumenpink created 2026-09-21 22:09                                         
                                                                              
  ### Context & Objective                                                     
                                                                              
  Following the pluggable FederationAdapter architecture designed in Phase 28,
  implement specialized adapters for Lemmy (threaded community forums, voting,
  post submission) and Bookwyrm (social book tracking, reviews, reading logs).
                                                                              
  ### Requirements                                                            
                                                                              
  1. Implement LemmyAdapter implementing FederationAdapter contract:          
      • FEP-1b12 Announce topic groups and threaded comment trees.            
      • Vote activities (Upvote/Downvote).                                    
  2. Implement BookwyrmAdapter implementing FederationAdapter contract:       
      • Book review schemas, reading status updates (Reading, Finished, Want  
      to Read).                                                               
  3. Register adapters into FederationManager.                                
  4. Full 3-tier test suite (Unit, Functional, Integration).                  

